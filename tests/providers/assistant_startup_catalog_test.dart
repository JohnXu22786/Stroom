import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/providers/assistant_provider.dart';

void main() {
  test('startup preserves installed assistants without bundled catalog changes',
      () async {
    final official = Assistant(
      id: 'installed-official-id',
      name: 'Installed official',
      prompt: 'User-approved prompt',
      official: true,
      officialCatalogId: 'stroom.official',
      remoteVersion: '1.2.3',
    );
    final custom = Assistant(
      id: 'custom-id',
      name: 'Custom',
      prompt: 'Custom prompt',
      skillIds: const ['saved-skill'],
    );
    final savedJson = jsonEncode([official.toMap(), custom.toMap()]);
    SharedPreferences.setMockInitialValues({'assistants': savedJson});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(assistantProvider.notifier);
    await notifier.ready;

    expect(container.read(assistantProvider).map((assistant) => assistant.id),
        [official.id, custom.id]);
    expect(container.read(assistantProvider).first.toMap(), official.toMap());
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('assistants'), savedJson);
  });

  test('fresh startup creates only the local default assistant', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(assistantProvider.notifier).ready;

    final assistants = container.read(assistantProvider);
    expect(assistants, hasLength(1));
    expect(assistants.single.official, isFalse);
    expect(assistants.single.officialCatalogId, isNull);
  });
}
