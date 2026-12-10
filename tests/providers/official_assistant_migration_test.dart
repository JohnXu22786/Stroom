import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/assistant_catalog_service.dart';
import 'package:stroom/models/remote_assistant_catalog.dart';
import 'package:stroom/services/assistant_update_service.dart';
import 'package:stroom/services/bundled_official_assistant_catalog.dart';

void main() {
  testWidgets(
    'adopts legacy official imports without claiming third-party IDs',
    (tester) async {
      const officialId = 'stroom.homework-tutor';
      final legacyOfficial = Assistant(
        id: 'legacy-official-local-id',
        name: 'Legacy official',
        prompt: 'Local prompt',
        remoteCatalogUrl: kDefaultAssistantCatalogUrl,
        remoteFileUrl:
            'https://raw.githubusercontent.com/JohnXu22786/stroom-prompts/main/official_assistants/homework/1.1.1/assistant.md',
        remoteAssistantId: officialId,
        remoteVersion: '1.1.1',
      );
      final thirdParty = Assistant(
        id: 'third-party-local-id',
        name: 'Third party',
        prompt: 'Third party prompt',
        remoteCatalogUrl: 'https://third-party.example/catalog.json',
        remoteAssistantId: officialId,
      );
      SharedPreferences.setMockInitialValues({
        'assistants': jsonEncode([legacyOfficial.toMap(), thirdParty.toMap()]),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(assistantProvider.notifier);
      await notifier.ready;
      final assistants = container.read(assistantProvider);
      final adopted = assistants.singleWhere(
        (item) => item.id == legacyOfficial.id,
      );
      final untouched = assistants.singleWhere(
        (item) => item.id == thirdParty.id,
      );
      expect(adopted.official, isTrue);
      expect(adopted.officialCatalogId, officialId);
      expect(untouched.official, isFalse);
      expect(untouched.remoteCatalogUrl, thirdParty.remoteCatalogUrl);
    },
  );

  test(
    'official rollback survives bundled sync and permits a later release',
    () async {
      SharedPreferences.setMockInitialValues({});
      final notifier = AssistantsNotifier();
      final local = Assistant(
        id: 'stable-local-id',
        name: 'Official assistant',
        prompt: 'Prompt one',
        settings: AssistantSettings(temperature: 0.2),
        defaultModelName: 'local model',
        remoteVersion: '1.0.0',
        remotePromptFingerprint: AssistantUpdateService.promptFingerprint(
          'Prompt one',
        ),
        official: true,
        officialCatalogId: 'official-test',
      );
      notifier.state = [local];

      Future<List<BundledOfficialAssistant>> bundled(
        String version,
        String prompt,
      ) async =>
          [
            BundledOfficialAssistant(
              'official-test',
              Assistant(
                name: 'Official $version',
                description: 'Description $version',
                emoji: version == '2.0.0' ? '🧭' : '🚀',
                prompt: prompt,
                remoteVersion: version,
                remotePromptFingerprint:
                    AssistantUpdateService.promptFingerprint(
                  prompt,
                ),
                official: true,
                officialCatalogId: 'official-test',
              ),
            ),
          ];

      await notifier.syncBundledOfficialAssistants(
        catalogLoader: () => bundled('2.0.0', 'Prompt two'),
      );
      expect(notifier.state.single.prompt, 'Prompt two');
      expect(notifier.state.single.name, 'Official 2.0.0');
      expect(notifier.state.single.id, local.id);
      expect(notifier.state.single.settings.temperature, 0.2);
      expect(notifier.state.single.defaultModelName, 'local model');

      expect(await notifier.restoreRemoteAssistant(local.id), isTrue);
      await notifier.syncBundledOfficialAssistants(
        catalogLoader: () => bundled('2.0.0', 'Prompt two'),
      );
      expect(notifier.state.single.prompt, 'Prompt one');
      expect(notifier.state.single.remoteVersion, '1.0.0');
      expect(notifier.state.single.name, 'Official assistant');
      expect(notifier.state.single.description, isEmpty);
      expect(notifier.state.single.emoji, '🤖');
      expect(notifier.state.single.suppressedOfficialVersion, '2.0.0');
      expect(
        notifier.state.single.remotePromptFingerprint,
        AssistantUpdateService.promptFingerprint('Prompt one'),
      );

      await notifier.syncBundledOfficialAssistants(
        catalogLoader: () => bundled('3.0.0', 'Prompt three'),
      );
      expect(notifier.state.single.remoteVersion, '3.0.0');
      expect(notifier.state.single.prompt, 'Prompt three');
      expect(notifier.state.single.name, 'Official 3.0.0');
      expect(notifier.state.single.remoteVersion, '3.0.0');
      expect(notifier.state.single.id, local.id);
      expect(notifier.state.single.settings.temperature, 0.2);
    },
  );

  test('official updates wait for an enabled safety review', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = AssistantsNotifier();
    final local = Assistant(
      id: 'reviewed-official-id',
      name: 'Reviewed official assistant',
      prompt: 'Prompt one',
      remoteVersion: '1.0.0',
      remotePromptFingerprint: AssistantUpdateService.promptFingerprint(
        'Prompt one',
      ),
      remoteSecurityReview: true,
      official: true,
      officialCatalogId: 'official-reviewed',
    );
    notifier.state = [local];

    await notifier.syncBundledOfficialAssistants(
      catalogLoader: () async => [
        BundledOfficialAssistant(
          'official-reviewed',
          Assistant(
            name: 'Reviewed official assistant v2',
            prompt: 'Prompt two',
            remoteVersion: '2.0.0',
            remotePromptFingerprint: AssistantUpdateService.promptFingerprint(
              'Prompt two',
            ),
            official: true,
            officialCatalogId: 'official-reviewed',
          ),
        ),
      ],
    );

    final updated = notifier.state.single;
    expect(updated.prompt, 'Prompt one');
    expect(updated.remoteVersion, '1.0.0');
    expect(updated.pendingOfficialPrompt, 'Prompt two');
    expect(updated.pendingOfficialVersion, '2.0.0');
    expect(updated.remoteSecurityReview, isTrue);
  });
}
