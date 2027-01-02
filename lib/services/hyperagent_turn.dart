import 'hyperagent_thread.dart';

/// Request no integrations. The server default for omitted integrationMode
/// is unverified. Do not advertise tools for this text route.
Map<String, Object?> hyperAgentTextTurn({
  required String text,
  required String model,
  required Set<String> grantedModels,
}) {
  if (text.trim().isEmpty ||
      !hyperAgentFamilies.containsKey(model) ||
      !grantedModels.contains(model)) {
    throw const FormatException('Invalid HyperAgent turn');
  }
  // The thread PATCH selects the model before this turn.
  return {
    'sessionId': null,
    'unifiedStream': true,
    'content': text,
    'enabledIntegrations': const <String>[],
    'enableExecuteScript': false,
    'enablePersistentSandbox': false,
    'enableWebpage': false,
    'enableSlides': false,
    'tablesEnabled': false,
    'enableWebSearch': false,
    'enableBrowser': false,
    'enableImageGeneration': false,
    'enableVideoGeneration': false,
    'enableAudioGeneration': false,
    'enableTranscription': false,
    'enableAvatarVideo': false,
    'enableExaFindSimilar': false,
    'enableExaAnswer': false,
    'enableExaResearch': false,
    'enableExaWebsets': false,
    'enableGeoTools': false,
    'hyperAppsEnabled': false,
    'documentsEnabled': false,
    'enableThreadSearch': false,
    'residentialProxyEnabled': false,
    'solveCaptchasEnabled': false,
    'debug': false,
    'globalTablesEnabled': false,
  };
}
