import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/camera_capture_settings_page.dart';
import 'package:stroom/services/camera_capture_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('selecting system camera saves the global capture preference', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: CameraCaptureSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('System camera'));
    await tester.pumpAndSettle();

    expect(await CameraCapturePreferences.read(), CameraCaptureMode.system);
    expect(find.text('Stroom camera'), findsOneWidget);
  });
}
