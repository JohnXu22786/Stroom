import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/locale_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/application.dart';
import 'package:stroom/startup/startup_app.dart';
import 'package:stroom/startup/startup_data_safety_block_page.dart';
import 'package:stroom/startup/startup_check_service.dart';
import 'package:stroom/startup/startup_page.dart';
import 'package:stroom/startup/startup_sequence_controller.dart';
import 'package:stroom/startup/startup_update_recovery.dart';
import 'package:stroom/services/data_migration_service.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/providers/update_provider.dart';

class _DocumentsDirectory extends PathProviderPlatform {
  _DocumentsDirectory(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && !tester.any(finder); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

class _RollbackUpdateNotifier extends UpdateNotifier {
  _RollbackUpdateNotifier({this.hasCandidate = true}) : super(dio: Dio());

  final bool hasCandidate;

  @override
  Future<StartupRollbackCandidate?> findStartupRollbackCandidate(
    String sourceVersion,
  ) async =>
      !hasCandidate
          ? null
          : StartupRollbackCandidate(
              version: sourceVersion,
              releaseNotes: 'Known stable release notes',
              downloadUrl:
                  'https://github.com/JohnXu22786/Stroom/releases/download/v$sourceVersion/Stroom-linux.AppImage',
            );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporaryDirectory;
  late PathProviderPlatform originalPathProvider;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'startup_app_test_',
    );
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsDirectory(
      temporaryDirectory.path,
    );
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetCache();
    // 迁移前备份需要可用的存储（JSON 测试模式）：
    // checkAndMigrate 在备份失败时会取消迁移（生产安全策略）。
    ManifestDatabase.enableTestMode();
    // 启动后任务标记是进程级的（错误边界重试不重复执行），
    // 每个测试用例需要复位以获得完整的启动后流程。
    resetPostStartupTasksFlag();
    // StartupApp 会在渐出时置位；先复位避免跨用例泄漏。
    startupReadyNotifier.value = false;
  });

  tearDown(() async {
    PathProviderPlatform.instance = originalPathProvider;
    AppStorage.resetCache();
    await temporaryDirectory.delete(recursive: true);
  });

  group('StartupApp - startup checks integration', () {
    test('detects stale format version and performs migration', () async {
      // Simulate an old format version
      SharedPreferences.setMockInitialValues({
        'data_format_version': 0,
        'provider_entries': jsonEncode([
          {'id': 'old_provider', 'type': 'llm', 'name': 'Old', 'configs': []},
        ]),
        'conversations': jsonEncode([
          {
            'id': 'conv1',
            'title': 'Test',
            'messages': [],
            'createdAt': DateTime.now().toIso8601String(),
          },
        ]),
      });
      AppStorage.resetCache();

      // Run the startup check (this is called by StartupApp._runStartupSequence)
      final migrationResult = await StartupCheckService.checkFormatVersion();
      expect(migrationResult.needsMigration, isTrue);

      // After migration: per-part versions should all be current
      final prefs = await SharedPreferences.getInstance();
      final stored = await DataMigrationService.getStoredPartVersions();
      for (final entry in DataMigrationService.currentPartVersions.entries) {
        expect(
          stored[entry.key],
          equals(entry.value),
          reason: 'part ${entry.key}',
        );
      }
      expect(
        prefs.containsKey('data_format_version'),
        isFalse,
        reason: '旧全局 key 迁移后退役',
      );
    });

    test('no migration needed when format version is current', () async {
      SharedPreferences.setMockInitialValues({
        'data_format_version': DataMigrationService.currentFormatVersion,
        'conversations': jsonEncode([
          {
            'id': 'conv1',
            'title': 'Normal',
            'messages': [],
            'createdAt': DateTime.now().toIso8601String(),
          },
        ]),
      });

      // Should detect no migration needed
      final issues = await StartupCheckService.validateDataFormats();
      expect(issues.isEmpty, isTrue);
    });

    test('validates data formats without crash recovery', () async {
      SharedPreferences.setMockInitialValues({
        'data_format_version': 1,
        'provider_entries': jsonEncode([
          {
            'id': 'test_llm',
            'type': 'llm',
            'name': 'Test Provider',
            'configs': [],
          },
        ]),
        'conversations': jsonEncode([
          {
            'id': 'conv1',
            'title': 'Test',
            'messages': [],
            'createdAt': DateTime.now().toIso8601String(),
          },
        ]),
      });

      // Validate data formats (does not involve crash recovery)
      final issues = await StartupCheckService.validateDataFormats();
      expect(
        issues.where((i) => i.severity == StartupIssueSeverity.error),
        isEmpty,
      );
    });
  });

  group('StartupApp - restart dialog flow', () {
    testWidgets('startup retry is disabled while checks are in flight', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            updateProvider.overrideWith((ref) => _RollbackUpdateNotifier()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: StartupDataSafetyBlockPage(
              block: const StartupBlock(
                reason: StartupBlockReason.startupCheckFailed,
                message: 'Startup checks failed.',
              ),
              onRetry: () {},
              retrying: true,
            ),
          ),
        ),
      );
      await tester.pump();

      final label = appLocalizationsForLocale(const Locale('en', 'US'))
          .startupRecoveryRetry;
      final retryButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, label),
      );
      expect(retryButton.onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'offers recorded exact previous version only for readable migration failure',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              updateProvider.overrideWith((ref) => _RollbackUpdateNotifier()),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const StartupDataSafetyBlockPage(
                block: StartupBlock(
                  reason: StartupBlockReason.migrationFailedRestored,
                  message: 'Migration failed and data was restored.',
                  migrationDescription: 'chat v1→v2',
                  recoverySourceVersion: '0.2.12',
                ),
              ),
            ),
          ),
        );
        final l10n = appLocalizationsForLocale(const Locale('en', 'US'));
        await _pumpUntilVisible(
          tester,
          find.text(l10n.startupSafetyRollbackButton),
        );
        expect(find.text(l10n.startupSafetyRollbackButton), findsOneWidget);
        expect(find.text(l10n.startupSafetyExportButton), findsOneWidget);
        expect(find.text(l10n.startupSafetyExitButton), findsOneWidget);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        expect(
          tester
              .widget<FilledButton>(find.byType(FilledButton).first)
              .onPressed,
          isNotNull,
        );

        await tester.tap(find.text(l10n.startupSafetyRollbackButton));
        await tester.pumpAndSettle();
        expect(find.text('0.2.12'), findsOneWidget);
        expect(find.text('Known stable release notes'), findsOneWidget);
        await tester.tap(find.text(l10n.startupSafetyRollbackContinue));
        await tester.pumpAndSettle();
        expect(
          find.text(l10n.startupSafetyRollbackConfirmTitle),
          findsOneWidget,
        );
        expect(
          find.text(l10n.startupSafetyRollbackConfirmMessage('0.2.12')),
          findsOneWidget,
        );
        await tester.tap(
          find.text(
            MaterialLocalizations.of(tester.element(find.byType(AlertDialog)))
                .cancelButtonLabel,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(l10n.startupSafetyExportButton), findsOneWidget);
        expect(find.text(l10n.startupSafetyExitButton), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'no-candidate copy and recovery actions fit narrow large-text view',
      (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final l10n = appLocalizationsForLocale(const Locale('en', 'US'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              updateProvider.overrideWith(
                (ref) => _RollbackUpdateNotifier(hasCandidate: false),
              ),
            ],
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const StartupDataSafetyBlockPage(
                  block: StartupBlock(
                    reason: StartupBlockReason.migrationFailedNoChanges,
                    message: 'The migration failed without changing data.',
                    migrationDescription: 'chat v1→v2',
                    recoverySourceVersion: '0.2.12',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(l10n.startupSafetyRollbackNoCandidate),
          findsOneWidget,
        );
        expect(find.text(l10n.startupSafetyExportButton), findsOneWidget);
        expect(find.text(l10n.startupSafetyExitButton), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('recovery release sheet fits a wide dark display', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final l10n = appLocalizationsForLocale(const Locale('en', 'US'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            updateProvider.overrideWith((ref) => _RollbackUpdateNotifier()),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const StartupDataSafetyBlockPage(
              block: StartupBlock(
                reason: StartupBlockReason.migrationFailedRestored,
                message: 'The migration failed and data was restored.',
                migrationDescription: 'chat v1→v2',
                recoverySourceVersion: '0.2.12',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.startupSafetyRollbackButton));
      await tester.pumpAndSettle();
      expect(find.text('0.2.12'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('safety block copy follows the saved app locale', (
      tester,
    ) async {
      tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({
        localePreferenceKey: 'zh_CN',
        'data_format_versions': jsonEncode({
          for (final part in DataParts.all)
            part: part == 'chat'
                ? DataParts.currentVersions[part]! + 1
                : DataParts.currentVersions[part],
        }),
      });
      AppStorage.resetCache();

      await tester.pumpWidget(
        const ProviderScope(child: StartupApp(enableDirectoryCutover: false)),
      );
      await _pumpUntilVisible(tester, find.text('数据安全保护'));

      expect(find.text('数据安全保护'), findsOneWidget);
      final l10n = AppLocalizations.of(tester.element(find.text('数据安全保护')))!;
      final currentChatVersion = DataParts.currentVersions['chat']!;
      final newerVersion =
          'chat v${currentChatVersion + 1} > v$currentChatVersion';

      expect(l10n.localeName, 'zh_CN');
      expect(find.text(l10n.startupSafetyExportButton), findsOneWidget);
      expect(find.text(l10n.startupSafetyExitButton), findsOneWidget);
      expect(find.text(l10n.startupSafetyUpdateButton), findsOneWidget);
      expect(find.text(l10n.startupSafetyRollbackButton), findsNothing);
      expect(
        find.text(l10n.startupSafetyNewerDataVersion(newerVersion)),
        findsOneWidget,
      );
      expect(l10n.startupSafetyCheckingUpdates, '正在检查更新...');
      expect(l10n.startupSafetyUpToDate, '已是最新版本');
    });

    testWidgets('safety block matches the app locale fallback', (tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'TW');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({
        'data_format_versions': jsonEncode({
          for (final part in DataParts.all)
            part: part == 'chat'
                ? DataParts.currentVersions[part]! + 1
                : DataParts.currentVersions[part],
        }),
      });
      AppStorage.resetCache();

      await tester.pumpWidget(
        const ProviderScope(child: StartupApp(enableDirectoryCutover: false)),
      );
      await _pumpUntilVisible(tester, find.text('Data safety protection'));

      expect(find.text('Data safety protection'), findsOneWidget);
      final l10n = AppLocalizations.of(
        tester.element(find.text('Data safety protection')),
      )!;
      final currentChatVersion = DataParts.currentVersions['chat']!;
      final newerVersion =
          'chat v${currentChatVersion + 1} > v$currentChatVersion';

      expect(l10n.localeName, 'en_US');
      expect(
        find.text(l10n.startupSafetyNewerDataVersion(newerVersion)),
        findsOneWidget,
      );
    });

    testWidgets(
      'migration restart dialog follows the saved Simplified Chinese locale, '
      'survives back, and proceeds to the main app',
      (tester) async {
        tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        // 旧版本数据 → 启动序列执行迁移 → 弹出本地化重启对话框。
        SharedPreferences.setMockInitialValues({
          localePreferenceKey: 'zh_CN',
          'data_format_version': 0,
          'provider_entries': jsonEncode([
            {'id': 'p1', 'type': 'llm', 'name': 'P1', 'configs': []},
          ]),
          'conversations': jsonEncode([]),
        });
        AppStorage.resetCache();

        // 移动端视口（HomePage 的底部导航仅在宽度 < 600 时渲染，
        // 便于断言主应用接管界面）。
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const ProviderScope(child: StartupApp(enableDirectoryCutover: false)),
        );
        await tester.pump();
        // 启动页先显示。
        expect(find.byType(StartupPage), findsOneWidget);
        final startupApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(startupApp.locale, const Locale('zh', 'CN'));
        expect(
          AppLocalizations.of(tester.element(find.byType(StartupPage)))
              ?.localeName,
          'zh_CN',
        );

        // 推进启动序列（最小显示 1.5s + 各检查延时 + 完成态 0.6s）。
        // 迁移链路包含大量真实文件 I/O（备份 ZIP 创建/清理），而
        // testWidgets 的 FakeAsync 不驱动真实 I/O —— 用 runAsync 让
        // 真实事件循环推进 I/O，再 pump 冲刷 fake 区间的微任务续体。
        // 用轮询等待对话框出现（上限宽松，慢机器不 flaky）。
        final zh = lookupAppLocalizations(const Locale('zh', 'CN'));
        var dialogShown = false;
        for (int i = 0; i < 300 && !dialogShown; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          dialogShown = tester.any(find.text(zh.startupMigrationTitle));
        }
        expect(dialogShown, isTrue, reason: '迁移完成后必须显示重启对话框');
        expect(find.text(zh.startupMigrationBody), findsOneWidget);
        expect(find.text(zh.startupMigrationExit), findsOneWidget);
        expect(find.text(zh.startupMigrationRestart), findsOneWidget);

        // Android 系统返回键不能关闭对话框（PopScope(canPop: false)），
        // 否则用户会永远停留在启动页。
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(
          find.text(zh.startupMigrationTitle),
          findsOneWidget,
          reason: '系统返回键不能关闭迁移重启对话框',
        );

        // 点击「退出应用」：移动端 SystemNavigator.pop() 在测试环境是
        // no-op，进程存活 → 启动页必须继续渐出进入主应用，绝不停留。
        await tester.tap(find.text(zh.startupMigrationExit));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle(
          const Duration(milliseconds: 50),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 5),
        );

        expect(find.text(zh.startupMigrationTitle), findsNothing);
        // 启动页（含 tagline）已从树中移除 → 主应用可见。
        expect(find.text('你的学习助理'), findsNothing);
        expect(
          find.byKey(const ValueKey('home-bottom-navigation')),
          findsOneWidget,
          reason: '主应用（HomePage）应已接管界面',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('migration restart dialog follows the saved English locale', (
      tester,
    ) async {
      tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      SharedPreferences.setMockInitialValues({
        localePreferenceKey: 'en_US',
        'data_format_version': 0,
        'provider_entries': jsonEncode([
          {'id': 'p1', 'type': 'llm', 'name': 'P1', 'configs': []},
        ]),
        'conversations': jsonEncode([]),
      });
      AppStorage.resetCache();

      await tester.pumpWidget(
        const ProviderScope(child: StartupApp(enableDirectoryCutover: false)),
      );
      final en = lookupAppLocalizations(const Locale('en', 'US'));
      var dialogShown = false;
      for (int i = 0; i < 300 && !dialogShown; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        dialogShown = tester.any(find.text(en.startupMigrationTitle));
      }

      expect(
        dialogShown,
        isTrue,
        reason: 'migration dialog should use saved locale',
      );
      expect(find.text(en.startupMigrationBody), findsOneWidget);
      expect(find.text(en.startupMigrationExit), findsOneWidget);
      expect(find.text(en.startupMigrationRestart), findsOneWidget);
      final dialog = tester.element(find.text(en.startupMigrationTitle));
      expect(AppLocalizations.of(dialog)?.localeName, 'en_US');
    });

    testWidgets(
      'startup recovery fallback follows saved locale and preserves diagnostic text',
      (tester) async {
        tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        SharedPreferences.setMockInitialValues({localePreferenceKey: 'zh_CN'});
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await container.read(localeProvider.notifier).load();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, _) => StartupErrorBoundary(
                locale: ref.watch(localeProvider),
                child: const _ThrowStartupDiagnostic(),
              ),
            ),
          ),
        );
        await tester.pump();

        final zh = lookupAppLocalizations(const Locale('zh', 'CN'));
        expect(find.text(zh.startupRecoveryTitle), findsOneWidget);
        expect(
          find.text('Bad state: diagnostic stays verbatim'),
          findsOneWidget,
        );
        expect(find.text(zh.startupRecoveryRetry), findsOneWidget);
        expect(tester.takeException(), isA<StateError>());

        await tester.pumpWidget(
          StartupErrorBoundary(
            locale: const Locale('zh', 'CN'),
            child: const _ThrowEmptyStartupDiagnostic(),
          ),
        );
        await tester.pump();
        expect(find.text(zh.startupRecoveryFallbackMessage), findsOneWidget);
        expect(find.text(zh.startupRecoveryRetry), findsOneWidget);
        expect(tester.takeException(), isA<_EmptyStartupDiagnostic>());

        await container.read(localeProvider.notifier).setLocaleCode('en_US');
        tester.platformDispatcher.localeTestValue = const Locale('zh', 'CN');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: Consumer(
              builder: (context, ref, _) => StartupErrorBoundary(
                locale: ref.watch(localeProvider),
                child: const _ThrowEmptyStartupDiagnostic(),
              ),
            ),
          ),
        );
        await tester.pump();

        final en = lookupAppLocalizations(const Locale('en', 'US'));
        expect(find.text(en.startupRecoveryFallbackMessage), findsOneWidget);
        expect(find.text(en.startupRecoveryRetry), findsOneWidget);
        expect(tester.takeException(), isA<_EmptyStartupDiagnostic>());
      },
    );
  });
}

class _ThrowEmptyStartupDiagnostic extends StatelessWidget {
  const _ThrowEmptyStartupDiagnostic();

  @override
  Widget build(BuildContext context) {
    throw _EmptyStartupDiagnostic();
  }
}

class _EmptyStartupDiagnostic implements Exception {
  @override
  String toString() => '';
}

class _ThrowStartupDiagnostic extends StatelessWidget {
  const _ThrowStartupDiagnostic();

  @override
  Widget build(BuildContext context) {
    throw StateError('diagnostic stays verbatim');
  }
}
