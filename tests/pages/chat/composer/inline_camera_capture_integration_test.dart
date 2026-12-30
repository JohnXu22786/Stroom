import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/widgets/inline_camera_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('chat camera cancel returns focus and keeps the draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final camera = _FakeCameraSession();

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(child: SizedBox.expand()),
                ChatComposerWidget(
                  onSend: (_, __) {},
                  onStop: () {},
                  onModelSelected: (_) {},
                  onEnabledToolsChanged: (_) {},
                  testCameraSessions: () async => [camera],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.enterText(input, 'draft text');
    await tester.pump();
    final focusNode = tester
        .widget<EditableText>(find.byType(EditableText).first)
        .focusNode;
    expect(focusNode.hasFocus, isTrue);

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsOneWidget,
    );
    expect(camera.initialized, isTrue);
    await tester.tap(find.byKey(const ValueKey('inline-camera-back')));
    await tester.pump();
    await tester.pump();

    expect(find.text('draft text'), findsOneWidget);
    expect(focusNode.hasFocus, isTrue);
    expect(
      find.byKey(const ValueKey('inline-camera-overlay-surface')),
      findsNothing,
    );
  });
}

class _FakeCameraSession implements InlineCameraSession {
  bool initialized = false;

  @override
  bool get isBackCamera => true;

  @override
  bool get isInitialized => initialized;

  @override
  Widget get preview => const ColoredBox(color: Colors.black87);

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Future<XFile> takePicture() => throw StateError('Capture was not requested');

  @override
  Future<void> setFlashMode(FlashMode mode) async {}

  @override
  Future<void> setFocusPoint(Offset point) async {}

  @override
  Future<void> setExposurePoint(Offset point) async {}

  @override
  Future<double> getMinZoomLevel() async => 1;

  @override
  Future<double> getMaxZoomLevel() async => 4;

  @override
  Future<void> setZoomLevel(double value) async {}

  @override
  Future<void> dispose() async {
    initialized = false;
  }
}
