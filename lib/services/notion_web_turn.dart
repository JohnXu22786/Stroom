import 'package:uuid/uuid.dart';

/// Offline request for one new, workspace-visible Notion thread.
Map<String, dynamic> notionWebTurn({
  required String spaceId,
  required String userId,
  required String model,
  required Set<String> grantedModels,
  required String text,
}) {
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
  );
  if (!uuid.hasMatch(spaceId) ||
      !uuid.hasMatch(userId) ||
      text.trim().isEmpty ||
      model.trim().isEmpty ||
      model.trim() != model ||
      !grantedModels.contains(model)) {
    throw const FormatException('Invalid Notion turn');
  }
  final now = DateTime.now().toUtc().toIso8601String();
  String id() => const Uuid().v4();
  return {
    'traceId': id(),
    'threadId': id(),
    'spaceId': spaceId,
    'createThread': true,
    'generateTitle': true,
    'asPatchResponse': true,
    'patchResponseVersion': 2,
    'isPartialTranscript': false,
    'saveAllThreadOperations': true,
    'setUnreadState': true,
    'createdSource': 'ai_module',
    'threadType': 'workflow',
    'threadParentPointer': {
      'table': 'space',
      'id': spaceId,
      'spaceId': spaceId,
    },
    'transcript': [
      {
        'id': id(),
        'type': 'config',
        'value': {
          'type': 'workflow',
          'modelFromUser': model != 'notion-ai',
          if (model != 'notion-ai') 'model': model,
          for (final flag in [
            'enableAgentAutomations',
            'enableAgentIntegrations',
            'enableCustomAgents',
            'enableScriptAgent',
            'enableAgentDiffs',
            'enableCsvAttachmentSupport',
            'enableComputer',
            'enableCreateAndRunThread',
            'enableAgentGenerateImage',
            'useWebSearch',
            'enableUserSessionContext',
            'isCustomAgent',
            'isAgentResearchRequest',
          ])
            flag: false,
          'searchScopes': [],
          'availableConnectors': [],
        },
      },
      {
        'id': id(),
        'type': 'context',
        'value': {
          'timezone': 'UTC',
          'surface': 'ai_module',
          'currentDatetime': now,
          'userId': userId,
          'spaceId': spaceId,
        },
      },
      {
        'id': id(),
        'type': 'user',
        'userId': userId,
        'createdAt': now,
        'value': [
          [text],
        ],
      },
    ],
  };
}
