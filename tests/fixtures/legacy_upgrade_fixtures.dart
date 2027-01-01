import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Synthetic, credential-free payloads matching the persisted formats in the
/// v0.5.x release tags. The tags share the same preference keys and v2 ZIP
/// layout. The fixtures track actual schema changes: CatCatch parameters change
/// after v0.5.1; v0.5.2 omits redundant message text and compacts historical
/// raw requests; v0.5.3 adds assistant remote-catalog metadata.
class LegacyUpgradeFixtures {
  LegacyUpgradeFixtures._();

  static const releaseTags = [
    'v0.5.0',
    'v0.5.0-hotfix',
    'v0.5.1',
    'v0.5.2',
    'v0.5.3',
    'v0.5.4',
    'v0.5.5',
    'v0.5.6',
  ];

  static const _conversationId = 'fixture-conversation';
  static const _attachmentPath = 'attachments/fixture.txt';
  static const _attachmentBytes = [83, 116, 114, 111, 111, 109];

  static bool isV052OrLater(String releaseTag) =>
      releaseTags.indexOf(releaseTag) >= 3;

  static bool usesNewCatCatchParams(String releaseTag) =>
      isV052OrLater(releaseTag);

  /// v0.5.6 changed per-model settings from display-name keys to a stable
  /// provider/model identity. Older releases wrote the display name.
  static String modelSettingsKey(String releaseTag) => releaseTag == 'v0.5.6'
      ? jsonEncode(['Synthetic provider', 'fixture-model-v1'])
      : 'Synthetic model | Synthetic provider';

  /// A SharedPreferences snapshot representative of the selected release.
  /// The model uses a fake endpoint and an empty credential field.
  static Map<String, Object> preferences(String releaseTag) {
    if (!releaseTags.contains(releaseTag)) {
      throw ArgumentError.value(releaseTag, 'releaseTag');
    }
    final is052OrLater = isV052OrLater(releaseTag);
    final is053OrLater = releaseTags.indexOf(releaseTag) >= 4;
    final message = <String, Object?>{
      'id': 'fixture-message',
      'role': 'assistant',
      'createdAt': '2026-01-01T00:00:00.000Z',
      if (!is052OrLater) ...{
        'content': 'Synthetic persisted response',
        'reasoningContent': 'Synthetic reasoning',
      },
      'reasoningSections': ['Synthetic reasoning'],
      'textSections': ['Synthetic persisted response'],
      'rawRequest': {
        'body': {
          'messages': [
            if (is052OrLater)
              {'role': 'user', 'content': '[previous message content omitted]'}
            else
              {'role': 'user', 'content': 'Synthetic historical input'},
            {'role': 'user', 'content': 'Synthetic current input'},
          ],
        },
      },
      'attachments': [
        {
          'id': 'fixture-attachment',
          'fileName': 'fixture.txt',
          'mimeType': 'text/plain',
          'fileType': 'text',
          'hash': 'f4f1dfdd43699dd4a98da6b0ad1e43af',
          'storagePath': _attachmentPath,
          'fileSize': _attachmentBytes.length,
          'createdAt': '2026-01-01T00:00:00.000Z',
          'conversationId': _conversationId,
        },
      ],
    };
    final assistant = <String, Object?>{
      'id': 'fixture-assistant',
      'name': 'Synthetic assistant',
      'prompt': 'Fixture only',
      // v0.5 persisted assistant defaults by name and API model identity.
      // Keep this alongside the conversation's own selection so upgrade
      // integration tests exercise both restore paths against migrated IDs.
      'defaultModelName': 'Synthetic model | Synthetic provider',
      'defaultModelId': 'fixture-model-v1',
      'defaultProviderName': 'Synthetic provider',
      'emoji': '🧪',
      'description': 'Credential-free migration fixture',
      'settings': {'temperature': 0.3, 'maxTokens': 128},
      if (is053OrLater) ...{
        'remoteAssistantId': 'fixture-catalog-entry',
        'remoteVersion': '1.0.0',
        'remoteFormat': 'json',
        'remoteSecurityReview': true,
      },
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
    };
    return {
      'data_format_versions': jsonEncode({
        'chat': 1,
        'settings': 2,
        'pictures': 1,
        'audio': 1,
        'videos': 1,
        'texts': 1,
        'tasks': 2,
        'anki': 0,
        'browserCookies': 0,
      }),
      'provider_entries': jsonEncode([
        {
          'id': 'fixture-provider-entry',
          'type': 'llm',
          'name': 'Synthetic provider',
          'enabled': true,
          'configs': [
            {
              'id': 'fixture-provider',
              'providerName': 'Synthetic provider',
              'host': 'https://example.invalid/v1',
              'key': '',
              'enabled': true,
              'models': [
                {
                  'id': 'fixture-model',
                  'name': 'Synthetic model',
                  'modelId': 'fixture-model-v1',
                  'typeConfig': {'context': 4096},
                  'supportStream': true,
                },
              ],
            },
          ],
        },
      ]),
      'assistants': jsonEncode([assistant]),
      'conversations': jsonEncode([
        {
          'id': _conversationId,
          'title': 'Synthetic conversation',
          'messages': [message],
          'lastUsedModelName': 'Synthetic model | Synthetic provider',
          'lastUsedModelId': 'fixture-model-v1',
          'lastUsedProviderName': 'Synthetic provider',
          'createdAt': '2026-01-01T00:00:00.000Z',
          'updatedAt': '2026-01-01T00:00:00.000Z',
        },
      ]),
      'active_conversation_id': _conversationId,
      'per_model_chat_settings': jsonEncode({
        modelSettingsKey(releaseTag): {
          'reasoningEnabled': true,
          'reasoningEffortEnabled': false,
          'reasoningEffort': 'medium',
          'reasoningParamValues': <String, String>{},
        },
      }),
      if (is052OrLater) 'app_locale_override': 'en_US',
    };
  }

  /// Builds a v2 backup as emitted by the v0.5.x tags. The archive layout is
  /// stable across those tags; synthetic content follows the selected release.
  static Uint8List zip(String releaseTag) {
    final archive = Archive();
    void addJson(String path, Object value) {
      final bytes = utf8.encode(jsonEncode(value));
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    final prefs = preferences(releaseTag);
    final chatKeys = {'conversations', 'active_conversation_id'};
    final chatData = <String, Object>{};
    final settings = <String, Object>{};
    for (final entry in prefs.entries) {
      if (entry.key == 'data_format_versions') continue;
      (chatKeys.contains(entry.key) ? chatData : settings)[entry.key] =
          entry.value;
    }

    addJson('manifest.json', {
      'version': 2,
      'createdAt': '2026-01-01T00:00:00.000Z',
      'appVersion': releaseTag,
      'dataParts': ['chat', 'settings', 'tasks'],
      'dataPartVersions': jsonDecode(prefs['data_format_versions']! as String),
      'fileInventoryVersion': 1,
      'includeMediaFiles': true,
      'fileInventories': {
        'chat': [
          {'path': _attachmentPath, 'size': _attachmentBytes.length},
        ],
        'tasks': <Map<String, Object>>[],
      },
    });
    addJson('stroom_manifest.json', {
      'image_records': [],
      'audio_records': [],
      'video_records': [],
      'text_records': [],
      'folders': [],
    });
    addJson('chat_data.json', chatData);
    addJson('settings.json', settings);
    addJson('synthesis/tasks.json', []);
    addJson('catcatch/tasks.json', []);
    addJson('background/tasks.json', []);
    addJson('task_flows/flows.json', taskFlows(releaseTag));
    addJson('task_flows/executions.json', []);
    archive.addFile(
      ArchiveFile(_attachmentPath, _attachmentBytes.length, _attachmentBytes),
    );
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static List<Map<String, Object>> taskFlows(String releaseTag) => [
        {
          'id': 'fixture-flow',
          'name': 'Synthetic flow',
          'description': '',
          'inputType': 'text',
          'blocks': [
            {
              'id': 'fixture-catcatch',
              'typeKey': 'catcatch',
              'params': usesNewCatCatchParams(releaseTag)
                  ? {
                      'outputPolicy': 'audio',
                      'resourceSelectionPolicy': 'automatic',
                    }
                  : {'audioOutput': true, 'automaticResourceSelection': true},
            },
          ],
          'createdAt': '2026-01-01T00:00:00.000Z',
          'updatedAt': '2026-01-01T00:00:00.000Z',
        },
      ];

  static List<int> get attachmentBytes =>
      List<int>.unmodifiable(_attachmentBytes);
  static String get attachmentPath => _attachmentPath;
}
