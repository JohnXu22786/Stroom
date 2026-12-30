import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/provider_config_page.dart';
import 'package:stroom/providers/provider_config.dart';

void main() {
  testWidgets('LLM settings offers Claude without a gateway preset on phones', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final entry = ProviderEntry(
      id: 'llm',
      type: 'llm',
      name: 'LLM',
      configs: [],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerEntriesProvider.overrideWith((ref) {
            final notifier = ProviderEntriesNotifier();
            notifier.state = ProviderEntriesState(entries: [entry]);
            return notifier;
          }),
        ],
        child: MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          locale: const Locale('zh', 'CN'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProviderConfigPage(entryId: entry.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('添加账号'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('llm_connector_picker_search')),
      'Claude',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('llm_connector_choice_claude')), findsOneWidget);
    expect(find.byKey(const ValueKey('llm_service_preset_claude-gateway')), findsNothing);
  });
}
