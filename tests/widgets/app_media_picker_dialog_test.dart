import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/audio_player_page.dart'
    show buildAudioTextPickerSubtitle;
import 'package:stroom/widgets/app_media_picker_dialog.dart';
import 'package:stroom/widgets/constrained_text.dart';

// ============================================================================
// Helper: A simple test record model
// ============================================================================

class _TestRecord {
  final String id;
  final String name;
  final String format;
  final int size;
  final String folder;

  const _TestRecord({
    required this.id,
    required this.name,
    this.format = 'wav',
    this.size = 1024,
    this.folder = '',
  });
}

// ============================================================================
// Helper: build test app wrapping the picker trigger
// ============================================================================

Widget _buildTestApp(Widget trigger) {
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: trigger),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
  );
}

// ============================================================================
// Helper: create a media picker config for testing
// ============================================================================

MediaPickerConfig<_TestRecord> _createTestConfig({
  String title = '测试选择器',
  bool multiSelect = false,
  List<_TestRecord> records = const [],
  Set<String> folders = const {},
  Uint8List? fileData,
  Widget Function(_TestRecord record)? subtitleBuilder,
}) {
  return MediaPickerConfig<_TestRecord>(
    title: title,
    emptyIcon: Icons.folder_outlined,
    emptyText: '暂无文件',
    fileIcon: Icons.insert_drive_file,
    fileIconColor: Colors.blue,
    multiSelect: multiSelect,
    loadRecords: () async => records,
    loadFolders: () async => folders,
    readFile: (record) async => fileData ?? Uint8List.fromList([1, 2, 3]),
    displayName: (record) => record.name,
    subtitleBuilder: subtitleBuilder ??
        (record) => Text(
              '${record.format.toUpperCase()}  ${_formatSize(record.size)}',
              style: const TextStyle(fontSize: 12),
            ),
  );
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

// ============================================================================
// Tests
// ============================================================================

void main() {
  group('UnifiedMediaPickerDialog', () {
    testWidgets(
      'selected preview chips fit three scaled lines and reveal overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const fittingName = 'a.b';
        const threeLineName = 'one two three';
        const overflowName =
            'media_picker_selected_filename_123456789_extra.txt';
        final config = _createTestConfig(
          records: const [
            _TestRecord(id: '1', name: fittingName),
            _TestRecord(id: '2', name: threeLineName),
            _TestRecord(id: '3', name: overflowName),
          ],
          multiSelect: true,
        );
        var animationsDisabled = true;
        var tickersActive = true;
        late void Function({bool? disabled, bool? active}) updateMotion;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) {
              updateMotion = ({disabled, active}) {
                setState(() {
                  if (disabled != null) {
                    animationsDisabled = disabled;
                  }
                  if (active != null) {
                    tickersActive = active;
                  }
                });
              };
              return TickerMode(
                enabled: tickersActive,
                child: MaterialApp(
                  locale: const Locale('en', 'US'),
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: const TextScaler.linear(2),
                      disableAnimations: animationsDisabled,
                    ),
                    child: child!,
                  ),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => ElevatedButton(
                        onPressed: () => showMediaPickerDialog(context, config),
                        child: const Text('Open'),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == fittingName,
          ),
        );
        await tester.pumpAndSettle();
        final previewBar = find.byKey(const Key('media_picker_preview_bar'));
        var previewList = find.descendant(
          of: previewBar,
          matching: find.byType(ListView),
        );
        expect(tester.getSize(previewList).height, 72);

        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedText && widget.data == threeLineName,
          ),
        );
        await tester.pumpAndSettle();

        previewList = find.descendant(
          of: previewBar,
          matching: find.byType(ListView),
        );
        expect(tester.getSize(previewList).height, greaterThan(72));
        final threeLineText = find.descendant(
          of: previewList,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedText && widget.data == threeLineName,
          ),
        );
        final threeLineContext = tester.element(threeLineText);
        final threeLinePainter = TextPainter(
          text: TextSpan(
            text: threeLineName,
            style: DefaultTextStyle.of(threeLineContext).style.merge(
                  const TextStyle(fontSize: 10),
                ),
          ),
          textDirection: Directionality.of(threeLineContext),
          textScaler: MediaQuery.textScalerOf(threeLineContext),
          locale: Localizations.maybeLocaleOf(threeLineContext),
        )..layout(maxWidth: 63);
        final threeLineMetrics = threeLinePainter.computeLineMetrics();
        expect(threeLineMetrics.length, greaterThanOrEqualTo(3));
        expect(tester.getSize(threeLineText).width, 63);
        final fittingText = find.descendant(
          of: previewList,
          matching: find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == fittingName,
          ),
        );
        final fittingChip = find
            .ancestor(
              of: fittingText,
              matching: find.byKey(const Key('media_picker_preview_chip')),
            )
            .first;
        final threeLineChip = find
            .ancestor(
              of: threeLineText,
              matching: find.byKey(const Key('media_picker_preview_chip')),
            )
            .first;
        expect(tester.getSize(fittingChip).height, 72);
        expect(tester.getSize(threeLineChip).height, greaterThan(72));
        final threeLineChipRect = tester.getRect(threeLineChip);
        final threeLineTextRect = tester.getRect(threeLineText);
        final expectedThreeLineHeight = threeLineMetrics
                .take(3)
                .fold<double>(0, (height, line) => height + line.height) +
            9;
        expect(threeLineChipRect.height, expectedThreeLineHeight);
        expect(
          threeLineTextRect.top,
          greaterThanOrEqualTo(threeLineChipRect.top + 4.5),
        );
        expect(
          threeLineTextRect.bottom,
          lessThanOrEqualTo(threeLineChipRect.bottom - 4.5),
        );

        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedText && widget.data == overflowName,
          ),
        );
        await tester.pumpAndSettle();

        previewList = find.descendant(
          of: previewBar,
          matching: find.byType(ListView),
        );
        expect(tester.getSize(previewList).height, greaterThan(72));
        final previewText = find.descendant(
          of: previewList,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedText && widget.data == overflowName,
          ),
        );
        final chip = find
            .ancestor(
              of: previewText,
              matching: find.byKey(const Key('media_picker_preview_chip')),
            )
            .first;
        expect(tester.getSize(previewText).width, 63);
        expect(tester.getSize(chip).width, 72);
        expect(tester.getSize(chip).height, greaterThan(72));
        final chipStack = find
            .ancestor(
              of: previewText,
              matching: find.byType(Stack),
            )
            .first;
        final removeButton = find
            .descendant(
              of: chipStack,
              matching: find.byIcon(Icons.close),
            )
            .first;
        expect(tester.getRect(removeButton).top, tester.getRect(chip).top - 6);
        expect(
          tester.getRect(previewText).top,
          greaterThanOrEqualTo(tester.getRect(previewList).top),
        );
        expect(
          tester.getRect(previewText).bottom,
          lessThanOrEqualTo(tester.getRect(previewList).bottom),
        );

        final textFinder = find.descendant(
          of: previewText,
          matching: find.text(overflowName),
        );
        updateMotion(disabled: false);
        await tester.pump();
        final start = tester.getTopLeft(textFinder);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getTopLeft(textFinder).dy, lessThan(start.dy));

        updateMotion(active: false);
        await tester.pump();
        final hiddenTop = tester.getTopLeft(textFinder);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.getTopLeft(textFinder), hiddenTop);

        updateMotion(active: true);
        await tester.pump();
        final resumedTop = tester.getTopLeft(textFinder);
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.getTopLeft(textFinder).dy, lessThan(resumedTop.dy));

        updateMotion(disabled: true);
        await tester.pump();
        final reducedMotionTop = tester.getTopLeft(textFinder);
        await tester.pump(const Duration(seconds: 2));
        expect(tester.getTopLeft(textFinder), reducedMotionTop);
        expect(find.text(overflowName), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'keeps picker controls and selected count within bounds at large text',
      (tester) async {
        const viewport = Size(320, 640);
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Widget buildApp(double textScale) => MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: MaterialApp(
                locale: const Locale('fr'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                  body: Builder(
                    builder: (context) => ElevatedButton(
                      onPressed: () => showMediaPickerDialog(
                        context,
                        _createTestConfig(
                          title: 'Sélecteur de médias',
                          records: const [
                            _TestRecord(id: '1', name: 'photo.png')
                          ],
                          multiSelect: true,
                        ),
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            );

        await tester.pumpWidget(buildApp(1));

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('photo.png'));
        await tester.pumpAndSettle();
        final bar = find.byKey(const Key('media_picker_preview_bar'));
        final count = find.text('1 fichiers sélectionnés');
        final clearButton = find.byKey(const Key('media_picker_clear_btn'));
        final clearRectAtOneX = tester.getRect(clearButton);
        expect(clearRectAtOneX.right, 320);
        expect(clearRectAtOneX.width, closeTo(179.1, 0.1));
        expect(tester.getSize(bar).height, 106);
        expect(tester.getRect(count).height, lessThan(20));
        final previewList =
            find.descendant(of: bar, matching: find.byType(ListView));
        expect(
          tester.getSize(previewList).height,
          72,
        );
        expect(
          tester.getRect(previewList).top - tester.getRect(bar).top,
          24.5,
        );

        await tester.pumpWidget(buildApp(3));
        await tester.pumpAndSettle();

        expect(bar, findsOneWidget);
        expect(count, findsOneWidget);
        final countRect = tester.getRect(count);
        final barRect = tester.getRect(bar);
        final appBarRect = tester.getRect(find.byType(AppBar));
        final clearRect = tester.getRect(clearButton);
        final titleRect = tester.getRect(
          find
              .descendant(
                of: find.byType(AppBar),
                matching: find.byType(ConstrainedText),
              )
              .first,
        );
        expect(clearRect.left, greaterThanOrEqualTo(appBarRect.left));
        expect(clearRect.right, lessThanOrEqualTo(appBarRect.right));
        expect(clearRect.width, lessThanOrEqualTo(320 * 0.36));
        expect(titleRect.left, greaterThanOrEqualTo(appBarRect.left));
        expect(titleRect.right, lessThanOrEqualTo(appBarRect.right));
        expect(
          tester.widget<TextButton>(clearButton).onPressed,
          isNotNull,
        );
        expect(find.text('Effacer (1)'), findsOneWidget);
        expect(countRect.top, greaterThanOrEqualTo(barRect.top));
        expect(countRect.bottom, lessThanOrEqualTo(barRect.bottom));
        final removeButton = find.descendant(
          of: bar,
          matching: find.byIcon(Icons.close),
        );
        expect(removeButton, findsOneWidget);
        expect(tester.getRect(removeButton).top, greaterThan(countRect.bottom));
        final confirmRect = tester.getRect(
          find.byKey(const Key('media_picker_confirm_btn')),
        );
        expect(confirmRect.top, greaterThanOrEqualTo(barRect.bottom));
        expect(confirmRect.bottom, lessThanOrEqualTo(viewport.height));
        expect(tester.takeException(), isNull);

        await tester.tap(clearButton);
        await tester.pump();
        expect(bar, findsNothing);
      },
    );

    testWidgets('wraps long metadata subtitles at narrow widths',
        (tester) async {
      const characterCount = '1.234.567 Zeichen im gespeicherten Text';
      const fileSize = '12,34 MB auf dem Gerät';
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showMediaPickerDialog(
                context,
                _createTestConfig(
                  records: const [
                    _TestRecord(id: 'long-metadata', name: 'fixture.txt'),
                  ],
                  subtitleBuilder: (_) => buildAudioTextPickerSubtitle(
                    context,
                    characterCount: characterCount,
                    fileSize: fileSize,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text(characterCount), findsOneWidget);
      expect(find.text(fileSize), findsOneWidget);
      expect(tester.takeException(), isNull);
      final subtitle = tester.widget<Wrap>(find.byType(Wrap).first);
      expect(subtitle.spacing, 8);
      expect(tester.getSize(find.byType(Wrap).first).height, greaterThan(14));

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(characterCount), findsOneWidget);
      expect(find.text(fileSize), findsOneWidget);
      expect(tester.getSize(find.byType(Wrap).first).height, lessThan(20));
    });

    testWidgets('shows loading state momentarily before data resolves',
        (tester) async {
      // Use a delayed future to keep loading visible
      await tester.pumpWidget(_buildTestApp(
        Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () => showMediaPickerDialog(
              context,
              MediaPickerConfig<_TestRecord>(
                title: '测试选择器',
                emptyIcon: Icons.folder_outlined,
                emptyText: '暂无文件',
                fileIcon: Icons.insert_drive_file,
                loadRecords: () => Future.delayed(
                    const Duration(seconds: 5), () => <_TestRecord>[]),
                loadFolders: () async => <String>{},
                readFile: (record) async => Uint8List.fromList([1, 2, 3]),
                displayName: (record) => record.name,
                subtitleBuilder: (record) => const Text(''),
              ),
            ),
            child: const Text('Open'),
          );
        }),
      ));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Loading indicator should be visible before data resolves
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Advance past the delayed future to avoid pending timer
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('shows empty state when no records', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: const []),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show empty state text
      expect(find.text('暂无文件'), findsOneWidget);
    });

    testWidgets('shows and retries record loading failures', (tester) async {
      var loadRecordsCalls = 0;
      const record = _TestRecord(id: '1', name: '恢复后的文件');
      final config = MediaPickerConfig<_TestRecord>(
        title: '测试选择器',
        emptyIcon: Icons.folder_outlined,
        emptyText: '暂无文件',
        fileIcon: Icons.insert_drive_file,
        loadRecords: () async {
          loadRecordsCalls++;
          if (loadRecordsCalls == 1) throw StateError('records unavailable');
          return [record];
        },
        loadFolders: () async => <String>{},
        displayName: (record) => record.name,
        subtitleBuilder: (record) => const Text(''),
      );

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => showMediaPickerDialog(context, config),
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('records unavailable'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('暂无文件'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(loadRecordsCalls, 2);
      expect(find.text('恢复后的文件'), findsOneWidget);
      expect(find.textContaining('records unavailable'), findsNothing);
    });

    testWidgets(
        'long load errors scroll so the full detail and retry stay reachable',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final errorDetail = List.filled(400, 'diagnostic detail ').join();
      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => showMediaPickerDialog(
            context,
            MediaPickerConfig<_TestRecord>(
              title: '测试选择器',
              emptyIcon: Icons.folder_outlined,
              emptyText: '暂无文件',
              fileIcon: Icons.insert_drive_file,
              loadRecords: () async => throw StateError(errorDetail),
              loadFolders: () async => <String>{},
              displayName: (record) => record.name,
              subtitleBuilder: (record) => const Text(''),
            ),
          ),
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      final errorText = find.textContaining(errorDetail);
      expect(errorText, findsOneWidget);
      final retry = find.text('重试');
      expect(retry, findsOneWidget);
      await tester.ensureVisible(retry);
      await tester.pump();
      expect(tester.getRect(retry).bottom, lessThanOrEqualTo(640));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows and retries folder loading failures', (tester) async {
      var loadFoldersCalls = 0;
      const record = _TestRecord(id: '1', name: '文件');
      final config = MediaPickerConfig<_TestRecord>(
        title: '测试选择器',
        emptyIcon: Icons.folder_outlined,
        emptyText: '暂无文件',
        fileIcon: Icons.insert_drive_file,
        loadRecords: () async => [record],
        loadFolders: () async {
          loadFoldersCalls++;
          if (loadFoldersCalls == 1) throw StateError('folders unavailable');
          return <String>{};
        },
        displayName: (record) => record.name,
        subtitleBuilder: (record) => const Text(''),
      );

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => showMediaPickerDialog(context, config),
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('folders unavailable'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('暂无文件'), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(loadFoldersCalls, 2);
      expect(find.text('文件'), findsOneWidget);
      expect(find.textContaining('folders unavailable'), findsNothing);
    });

    testWidgets('shows records when data is loaded', (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '测试文件1', format: 'wav', size: 2048),
        const _TestRecord(id: '2', name: '测试文件2', format: 'mp3', size: 4096),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show file names
      expect(find.text('测试文件1'), findsOneWidget);
      expect(find.text('测试文件2'), findsOneWidget);
      // Should show format and size info
      expect(find.textContaining('WAV'), findsWidgets);
      expect(find.textContaining('MP3'), findsWidgets);
    });

    testWidgets('single-select: tapping item closes dialog and returns data', (
      tester,
    ) async {
      List<MapEntry<String, Uint8List>>? pickerResult;

      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  pickerResult = await showMediaPickerDialog(
                    context,
                    _createTestConfig(
                      records: records,
                      multiSelect: false,
                      fileData: Uint8List.fromList([10, 20, 30]),
                    ),
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the file
      await tester.tap(find.text('测试文件'));
      await tester.pumpAndSettle();

      // Should return the selected file (key is the displayName, no extension)
      expect(pickerResult, isNotNull);
      expect(pickerResult!.length, equals(1));
      expect(pickerResult!.first.key, '测试文件');
      expect(pickerResult!.first.value, equals([10, 20, 30]));
    });

    testWidgets(
        'single-select: onRecordPicked fires with the record before closing',
        (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];
      _TestRecord? picked;

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    fileIconColor: Colors.blue,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async =>
                        Uint8List.fromList([10, 20, 30]),
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    onRecordPicked: (record) async {
                      picked = record;
                    },
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('测试文件'));
      await tester.pumpAndSettle();

      // The callback received the full record (not just bytes) and ran
      // before the dialog closed.
      expect(picked, isNotNull);
      expect(picked!.id, '1');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets(
        'single-select without readFile: path-only mode resolves via '
        'onRecordPicked and pops an empty result', (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];
      _TestRecord? picked;
      List<MapEntry<String, Uint8List>>? pickerResult;

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  pickerResult = await showMediaPickerDialog(
                    context,
                    MediaPickerConfig<_TestRecord>(
                      title: '测试选择器',
                      emptyIcon: Icons.folder_outlined,
                      emptyText: '暂无文件',
                      fileIcon: Icons.insert_drive_file,
                      fileIconColor: Colors.blue,
                      loadRecords: () async => records,
                      loadFolders: () async => <String>{},
                      // No readFile — path-only mode.
                      displayName: (record) => record.name,
                      subtitleBuilder: (record) => const Text(''),
                      onRecordPicked: (record) async {
                        picked = record;
                      },
                    ),
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('测试文件'));
      await tester.pumpAndSettle();

      expect(picked, isNotNull);
      expect(picked!.id, '1');
      expect(pickerResult, isNotNull);
      expect(pickerResult, isEmpty); // path-only: no bytes carried
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets(
        'single-select: a throwing onRecordPicked still pops '
        'the dialog (no hang, no unhandled error)', (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    fileIconColor: Colors.blue,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => Uint8List.fromList([1, 2, 3]),
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    onRecordPicked: (record) async {
                      throw StateError('boom');
                    },
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('测试文件'));
      await tester.pumpAndSettle();

      // The dialog closed despite the throwing callback.
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('single-select: dialog closes after item tap', (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Dialog is visible
      expect(find.text('测试选择器'), findsOneWidget);

      // Tap the file
      await tester.tap(find.text('测试文件'));
      await tester.pumpAndSettle();

      // Dialog should be dismissed
      expect(find.text('测试选择器'), findsNothing);
    });

    testWidgets('multi-select: shows checkboxes and preview bar', (
      tester,
    ) async {
      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
        const _TestRecord(id: '2', name: '文件2', format: 'mp3', size: 2048),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records, multiSelect: true),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show checkboxes (multi-select mode)
      expect(find.byType(Checkbox), findsNWidgets(2));

      // Tap first file to select
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Preview bar should appear
      expect(find.byKey(const Key('media_picker_preview_bar')), findsOneWidget);

      // Confirm button should show count
      expect(find.textContaining('确定'), findsWidgets);
    });

    testWidgets('multi-select: confirm button returns selected items', (
      tester,
    ) async {
      List<MapEntry<String, Uint8List>>? pickerResult;

      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  pickerResult = await showMediaPickerDialog(
                    context,
                    _createTestConfig(records: records, multiSelect: true),
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Select the file
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap confirm
      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();

      // Should return the selected file (key is the displayName, no extension)
      expect(pickerResult, isNotNull);
      expect(pickerResult!.length, equals(1));
      expect(pickerResult!.first.key, '文件1');
    });

    testWidgets('multi-select: confirm waits for pending file reads', (
      tester,
    ) async {
      final pendingRead = Completer<Uint8List?>();
      List<MapEntry<String, Uint8List>>? pickerResult;
      const record = _TestRecord(id: '1', name: '待读取文件');

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () async {
            pickerResult = await showMediaPickerDialog(
              context,
              MediaPickerConfig<_TestRecord>(
                title: '测试选择器',
                emptyIcon: Icons.folder_outlined,
                emptyText: '暂无文件',
                fileIcon: Icons.insert_drive_file,
                multiSelect: true,
                loadRecords: () async => [record],
                loadFolders: () async => <String>{},
                readFile: (_) => pendingRead.future,
                displayName: (item) => item.name,
                subtitleBuilder: (_) => const Text(''),
              ),
            );
          },
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('待读取文件'));
      await tester.pump();

      final confirmButton = find.byKey(const Key('media_picker_confirm_btn'));
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
      await tester.tap(confirmButton);
      await tester.pump();
      expect(find.text('待读取文件'), findsOneWidget);
      expect(pickerResult, isNull);

      final fileBytes = Uint8List.fromList([1, 2, 3]);
      pendingRead.complete(fileBytes);
      await tester.pump();
      await tester.pump();

      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(pickerResult, hasLength(1));
      expect(pickerResult!.single.key, '待读取文件');
      expect(pickerResult!.single.value, fileBytes);
    });

    testWidgets('canceling a pending read re-enables confirmation', (
      tester,
    ) async {
      final pendingRead = Completer<Uint8List?>();
      List<MapEntry<String, Uint8List>>? pickerResult;
      const record = _TestRecord(id: '1', name: '待读取文件');

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () async {
            pickerResult = await showMediaPickerDialog(
              context,
              MediaPickerConfig<_TestRecord>(
                title: '测试选择器',
                emptyIcon: Icons.folder_outlined,
                emptyText: '暂无文件',
                fileIcon: Icons.insert_drive_file,
                multiSelect: true,
                loadRecords: () async => [record],
                loadFolders: () async => <String>{},
                readFile: (_) => pendingRead.future,
                displayName: (item) => item.name,
                subtitleBuilder: (_) => const Text(''),
              ),
            );
          },
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('待读取文件'));
      await tester.pump();

      final confirmButton = find.byKey(const Key('media_picker_confirm_btn'));
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNull);
      await tester.tap(find.text('待读取文件'));
      await tester.pump();
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);

      pendingRead.complete(Uint8List.fromList([1, 2, 3]));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('media_picker_preview_bar')), findsNothing);

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(pickerResult, isEmpty);
    });

    testWidgets('multi-select: clear button removes all selections', (
      tester,
    ) async {
      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records, multiSelect: true),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Select the file
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Preview bar should appear
      expect(find.byKey(const Key('media_picker_preview_bar')), findsOneWidget);

      // Tap clear
      await tester.tap(find.byKey(const Key('media_picker_clear_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Preview bar should be gone
      expect(find.byKey(const Key('media_picker_preview_bar')), findsNothing);
    });

    testWidgets('clearing selection invalidates pending file reads', (
      tester,
    ) async {
      final pendingRead = Completer<Uint8List?>();
      List<MapEntry<String, Uint8List>>? pickerResult;
      final records = [
        const _TestRecord(id: '1', name: '文件1'),
        const _TestRecord(id: '2', name: '文件2'),
      ];

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () async {
            pickerResult = await showMediaPickerDialog(
              context,
              MediaPickerConfig<_TestRecord>(
                title: '测试选择器',
                emptyIcon: Icons.folder_outlined,
                emptyText: '暂无文件',
                fileIcon: Icons.insert_drive_file,
                multiSelect: true,
                loadRecords: () async => records,
                loadFolders: () async => <String>{},
                readFile: (record) => record.id == '2'
                    ? pendingRead.future
                    : Future.value(Uint8List.fromList([1])),
                displayName: (record) => record.name,
                subtitleBuilder: (record) => const Text(''),
              ),
            );
          },
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('文件1'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('文件2'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('media_picker_clear_btn')));
      await tester.pump();

      pendingRead.complete(Uint8List.fromList([2]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('media_picker_preview_bar')), findsNothing);

      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();
      expect(pickerResult, isEmpty);
    });

    testWidgets('pending file reads do not update a disposed dialog', (
      tester,
    ) async {
      final pendingRead = Completer<Uint8List?>();
      final records = [const _TestRecord(id: '1', name: '文件1')];

      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => showMediaPickerDialog(
            context,
            MediaPickerConfig<_TestRecord>(
              title: '测试选择器',
              emptyIcon: Icons.folder_outlined,
              emptyText: '暂无文件',
              fileIcon: Icons.insert_drive_file,
              multiSelect: true,
              loadRecords: () async => records,
              loadFolders: () async => <String>{},
              readFile: (record) => pendingRead.future,
              displayName: (record) => record.name,
              subtitleBuilder: (record) => const Text(''),
            ),
          ),
          child: const Text('Open'),
        );
      })));

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      pendingRead.complete(Uint8List.fromList([1]));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('folder navigation: shows folders and navigates into them', (
      tester,
    ) async {
      final records = [
        const _TestRecord(
          id: '1',
          name: '内部文件',
          format: 'wav',
          size: 512,
          folder: '子文件夹',
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records, folders: {'子文件夹'}),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show folder (not the file since it's in a folder)
      expect(find.text('子文件夹'), findsOneWidget);
      expect(find.text('内部文件'), findsNothing);

      // Navigate into folder
      await tester.tap(find.text('子文件夹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show the file inside the folder
      expect(find.text('内部文件'), findsOneWidget);
    });

    testWidgets('long back-row labels stay bounded and navigation still works',
        (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const parent = '父目录名称特别特别特别特别长';
      const child = '子目录名称特别特别特别特别长';
      await tester.pumpWidget(_buildTestApp(Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => showMediaPickerDialog(
            context,
            _createTestConfig(
              folders: {parent, '$parent/$child'},
              records: [
                const _TestRecord(
                  id: 'long',
                  name: '记录',
                  folder: '$parent/$child',
                ),
              ],
            ),
          ),
          child: const Text('Open'),
        );
      })));
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text(parent));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text(child));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byKey(const Key('media_picker_back_item')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('media_picker_back_item')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(parent), findsWidgets);
      expect(find.byKey(const Key('media_picker_back_item')), findsOneWidget);

      await tester.tap(find.byKey(const Key('media_picker_back_item')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('media_picker_back_item')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('folder navigation: back button returns to parent', (
      tester,
    ) async {
      final records = [
        const _TestRecord(
          id: '1',
          name: '内部文件',
          format: 'wav',
          size: 512,
          folder: '子文件夹',
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  _createTestConfig(records: records, folders: {'子文件夹'}),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Navigate into folder
      await tester.tap(find.text('子文件夹'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should see back button with the short current-folder label at its
      // original trailing edge.
      final backItem = find.byKey(const Key('media_picker_back_item'));
      expect(backItem, findsOneWidget);
      final currentFolder = find.descendant(
        of: backItem,
        matching: find.text('子文件夹'),
      );
      final cardRect = tester.getRect(backItem);
      final labelRect = tester.getRect(currentFolder);
      expect((cardRect.right - 24 - labelRect.right).abs(), lessThan(1));

      // Tap back
      await tester.tap(find.byKey(const Key('media_picker_back_item')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should be back at root
      expect(find.text('子文件夹'), findsOneWidget);
      expect(find.text('内部文件'), findsNothing);
    });

    testWidgets('close button dismisses dialog without result', (tester) async {
      List<MapEntry<String, Uint8List>>? pickerResult;

      final records = [
        const _TestRecord(id: '1', name: '测试文件', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  pickerResult = await showMediaPickerDialog(
                    context,
                    _createTestConfig(records: records),
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Close the dialog
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // Should return null
      expect(pickerResult, isNull);
    });

    testWidgets(
        'handles file read failure with island feedback (single-select)', (
      tester,
    ) async {
      final records = [
        const _TestRecord(id: '1', name: '缺失文件', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => null, // File read fails
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Try to select the file
      await tester.tap(find.text('缺失文件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Read failures appear as island feedback and keep the picker open.
      expect(find.text('无法读取文件'), findsAtLeastNWidgets(1));
      expect(find.byType(SnackBar), findsNothing);
      // Dialog should remain open
      expect(find.text('测试选择器'), findsOneWidget);
    });

    testWidgets('handles file read failure with island feedback (multi-select)',
        (
      tester,
    ) async {
      final records = [
        const _TestRecord(id: '1', name: '缺失文件', format: 'wav', size: 1024),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => null, // File read fails
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Try to select the file
      await tester.tap(find.text('缺失文件'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Read failures appear as island feedback and keep the picker open.
      expect(find.text('无法读取文件'), findsAtLeastNWidgets(1));
      expect(find.byType(SnackBar), findsNothing);
      // Dialog should remain open
      expect(find.text('测试选择器'), findsOneWidget);
    });

    // ====================================================================
    // thumbnailBuilder tests
    // ====================================================================

    testWidgets('uses custom thumbnailBuilder when provided', (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '视频文件', format: 'mp4', size: 4096),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.videocam,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => Uint8List.fromList([1, 2, 3]),
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    thumbnailBuilder: (record) => const SizedBox(
                      key: Key('custom_thumbnail'),
                      width: 44,
                      height: 44,
                      child: Icon(Icons.movie, size: 22),
                    ),
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Custom thumbnail should be visible instead of default icon
      expect(find.byKey(const Key('custom_thumbnail')), findsOneWidget);
      // Default file icon should not be present
      expect(find.byIcon(Icons.videocam), findsNothing);
    });

    testWidgets('shows default icon when thumbnailBuilder is null',
        (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '普通文件', format: 'txt', size: 256),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    fileIconColor: Colors.blue,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => Uint8List.fromList([1, 2, 3]),
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    // thumbnailBuilder intentionally omitted (null)
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Default file icon should be visible
      expect(find.byIcon(Icons.insert_drive_file), findsOneWidget);
    });

    testWidgets('thumbnailBuilder renders per-record custom widget',
        (tester) async {
      final records = [
        const _TestRecord(id: '1', name: '文件A', format: 'mp4', size: 1024),
        const _TestRecord(id: '2', name: '文件B', format: 'mov', size: 2048),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.videocam,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    readFile: (record) async => Uint8List.fromList([1, 2, 3]),
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    thumbnailBuilder: (record) => Container(
                      key: Key('thumb_${record.id}'),
                      color: Colors.black,
                      child: Text(
                        record.format,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Each record should have its own thumbnail widget
      expect(find.byKey(const Key('thumb_1')), findsOneWidget);
      expect(find.byKey(const Key('thumb_2')), findsOneWidget);
      // Format text from thumbnails should be visible
      expect(find.text('mp4'), findsOneWidget);
      expect(find.text('mov'), findsOneWidget);
    });

    // ====================================================================
    // Path-only multi-select (onRecordsPicked, no readFile) — used by the
    // task flow run input (resolve storage paths, buffer no bytes)
    // ====================================================================

    testWidgets(
        'path-only multi-select: onRecordsPicked resolves all records '
        'before the dialog pops, without readFile', (tester) async {
      List<String> resolvedPaths = [];

      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
        const _TestRecord(id: '2', name: '文件2', format: 'mp3', size: 2048),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    // readFile intentionally omitted (null) — path-only
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    onRecordsPicked: (selected) async {
                      resolvedPaths = [
                        for (final r in selected) '/storage/${r.id}.wav',
                      ];
                    },
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Select both files
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('文件2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Confirm: resolver runs before the dialog closes
      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();

      expect(resolvedPaths, ['/storage/1.wav', '/storage/2.wav']);
      // Dialog closed
      expect(find.text('测试选择器'), findsNothing);
    });

    testWidgets(
        'path-only multi-select: unchecking a file excludes it from '
        'onRecordsPicked', (tester) async {
      List<String> resolvedPaths = [];

      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
        const _TestRecord(id: '2', name: '文件2', format: 'mp3', size: 2048),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    onRecordsPicked: (selected) async {
                      resolvedPaths = [
                        for (final r in selected) '/storage/${r.id}.wav',
                      ];
                    },
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('文件2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Uncheck 文件2 — the preview bar also shows a 文件2 chip, so target
      // the list tile (the preview bar may cover it — bring it back first).
      final fileTwoTile = find.text('文件2').first;
      await tester.ensureVisible(fileTwoTile);
      await tester.tap(fileTwoTile);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();

      expect(resolvedPaths, ['/storage/1.wav']);
    });

    testWidgets(
        'path-only multi-select: removing a file from the preview bar '
        'excludes it from onRecordsPicked', (tester) async {
      List<String> resolvedPaths = [];

      final records = [
        const _TestRecord(id: '1', name: '文件1', format: 'wav', size: 1024),
        const _TestRecord(id: '2', name: '文件2', format: 'mp3', size: 2048),
      ];

      await tester.pumpWidget(
        _buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => showMediaPickerDialog(
                  context,
                  MediaPickerConfig<_TestRecord>(
                    title: '测试选择器',
                    emptyIcon: Icons.folder_outlined,
                    emptyText: '暂无文件',
                    fileIcon: Icons.insert_drive_file,
                    multiSelect: true,
                    loadRecords: () async => records,
                    loadFolders: () async => <String>{},
                    displayName: (record) => record.name,
                    subtitleBuilder: (record) => const Text(''),
                    onRecordsPicked: (selected) async {
                      resolvedPaths = [
                        for (final r in selected) '/storage/${r.id}.wav',
                      ];
                    },
                  ),
                ),
                child: const Text('Open'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Select both files, then remove 文件1 via its preview-bar chip.
      await tester.tap(find.text('文件1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('文件2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final chipCloseIcons = find.descendant(
        of: find.byKey(const Key('media_picker_preview_bar')),
        matching: find.byIcon(Icons.close),
      );
      expect(chipCloseIcons, findsNWidgets(2));
      await tester.tap(chipCloseIcons.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();

      expect(resolvedPaths, ['/storage/2.wav']);
    });
  });
}
