import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/settings_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/capability_permissions.dart';

void main() {
  testWidgets(
    'mobile settings routes return and assistant exclusions persist',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(SettingsPage));
      final s = AppLocalizations.of(ctx)!;
      final container = ProviderScope.containerOf(ctx, listen: false);
      for (final title in [
        s.settingsThemeDisplay,
        s.capabilitiesSettingsTitle,
      ]) {
        await tester.tap(
          find
              .ancestor(of: find.text(title), matching: find.byType(ListTile))
              .first,
        );
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('settings-search-field')), findsOneWidget);
      }
      await tester.tap(find.text(s.capabilitiesSettingsTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.capabilitiesManageAssistants));
      await tester.pumpAndSettle();
      final first = container.read(assistantProvider).first;
      await tester.tap(find.text(first.name));
      await tester.pumpAndSettle();
      final tile = find.byKey(
        const Key('assistant-skill-$kIntelligentUiCapabilityId'),
      );
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.skillSaveAction));
      await tester.pumpAndSettle();
      expect(
        container.read(assistantProvider).first.deniedSkillIds,
        contains(kIntelligentUiCapabilityId),
      );
    },
  );
}
