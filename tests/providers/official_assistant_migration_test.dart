import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/assistant_catalog_service.dart';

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
}
