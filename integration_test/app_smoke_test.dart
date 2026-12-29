import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/application.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/theme_provider.dart';
import 'package:stroom/providers/update_provider.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/startup/startup_app.dart';
import 'package:stroom/startup/startup_page.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// End-to-end smoke tests for Stroom's real startup and home navigation.
///
/// These tests run under `flutter test integration_test/` (i.e. inside
/// `xvfb-run` on the nightly CI runner). They use isolated platform storage
/// and replace the post-startup update request to keep the app hermetic.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    binding.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
    SharedPreferences.setMockInitialValues({
      'data_format_versions': jsonEncode(
        DataMigrationService.currentPartVersions,
      ),
    });

    sandbox = await Directory.systemTemp.createTemp('stroom-app-smoke-');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _SandboxPathProvider(sandbox.path);
    await Directory('${sandbox.path}/support').create();
    await Directory('${sandbox.path}/cache').create();
    await Directory('${sandbox.path}/temporary').create();
    await Directory('${sandbox.path}/snapshots').create();
    AppStorage.resetCache();
    ManifestDatabase.enableTestMode();
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    resetPostStartupTasksFlag();
    startupReadyNotifier.value = false;
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    AttachmentStorage.directoryMode = false;
  });

  tearDown(() async {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    AttachmentStorage.directoryMode = false;
    startupReadyNotifier.value = false;
    resetPostStartupTasksFlag();
    StartupPreferences.debugUseLegacyPreferencesForTesting = false;
    PathProviderPlatform.instance = originalPathProvider;
    AppStorage.resetCache();
    binding.platformDispatcher.clearLocaleTestValue();
    if (await sandbox.exists()) await sandbox.delete(recursive: true);
  });

  /// Uses the same app-level theme override as `main()` and keeps update
  /// checks offline while the real startup controller and widgets run.
  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => ThemeNotifier()),
        updateProvider.overrideWith((ref) => _OfflineUpdateNotifier()),
      ],
      child: child,
    );
  }

  Future<void> waitForHome(WidgetTester tester) async {
    final homePage = find.byType(HomePage);
    final startupPage = find.byType(StartupPage);
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (homePage.evaluate().isNotEmpty && startupPage.evaluate().isEmpty) {
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    fail('Timed out waiting for StartupApp to reveal the home page.');
  }

  Future<void> waitForStartupStorage(WidgetTester tester) async {
    final launchesFile = File('${sandbox.path}/app_launches.json');
    final snapshotsDirectory = Directory('${sandbox.path}/snapshots');
    for (var attempt = 0; attempt < 100; attempt++) {
      final ready = await tester.runAsync(() async {
        if (!await launchesFile.exists()) return false;
        await for (final entry in snapshotsDirectory.list()) {
          if (entry is File) return true;
        }
        return false;
      });
      if (ready == true) return;
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    fail('Timed out waiting for startup storage writes to finish.');
  }

  Finder constrainedText(String value) => find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == value,
        description: 'ConstrainedText "$value"',
      );

  Finder navigationTab(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.role == SemanticsRole.tab &&
            widget.properties.label == label,
        description: 'home navigation tab "$label"',
      );

  Future<void> launchToHome(WidgetTester tester) async {
    // Use a phone-like portrait surface so the icon-only bottom navigation
    // and the home content follow their compact layout.
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(wrap(const StartupApp()));
    await waitForHome(tester);
    await waitForStartupStorage(tester);
    final strings = AppLocalizations.of(tester.element(find.byType(HomePage)))!;
    expect(constrainedText(strings.homeWelcome), findsOneWidget);
    expect(find.byType(StartupPage), findsNothing);
    expect(tester.takeException(), isNull);
  }

  testWidgets('app completes startup and shows the home page', (tester) async {
    await launchToHome(tester);
  });

  testWidgets('app can navigate from home to settings', (tester) async {
    await launchToHome(tester);
    final strings = AppLocalizations.of(tester.element(find.byType(HomePage)))!;

    expect(
      constrainedText(strings.homeWelcome),
      findsOneWidget,
      reason: 'Home page welcome text should be visible after startup.',
    );

    // The portrait navigation is icon-only; labels are exposed through tab
    // semantics, so locate the Settings destination by its accessible label.
    final settingsTab = navigationTab(strings.navSettings);
    expect(settingsTab, findsOneWidget);
    await tester.tap(settingsTab);
    await tester.pumpAndSettle();

    expect(
      find.text(strings.settingsSectionGeneral),
      findsOneWidget,
      reason: 'Settings page should be visible after tapping the settings tab.',
    );
    expect(
      find.ancestor(
        of: constrainedText(strings.settingsPageTitle),
        matching: find.byType(AppBar),
      ),
      findsOneWidget,
      reason:
          'Settings page AppBar with its localized title should be visible.',
    );
    expect(tester.takeException(), isNull);
  });
}

class _SandboxPathProvider extends PathProviderPlatform {
  _SandboxPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => '$root/support';

  @override
  Future<String?> getApplicationCachePath() async => '$root/cache';

  @override
  Future<String?> getTemporaryPath() async => '$root/temporary';
}

class _OfflineUpdateNotifier extends UpdateNotifier {
  @override
  Future<void> cleanupStaleInstallerFiles() async {}

  @override
  Future<void> loadAcceptPreRelease() async {}

  @override
  Future<void> checkForUpdate({bool silent = false}) async {}
}
