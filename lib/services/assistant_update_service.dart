import '../models/assistant.dart';
import '../models/remote_assistant_catalog.dart';
import 'chat_adapter.dart' show AvailableModel;
import 'assistant_catalog_service.dart';

class AssistantUpdateService {
  static Assistant replacementFromDefinition(
    RemoteAssistantDefinition definition, {
    required AvailableModel? resolvedModel,
  }) =>
      definition.toAssistant(
        defaultModelName:
            resolvedModel?.displayName ?? definition.defaultModelName,
        defaultModelId: resolvedModel?.modelId ?? definition.defaultModelId,
        defaultProviderName:
            resolvedModel?.providerName ?? definition.defaultProviderName,
        defaultToolNames: definition.defaultToolNames,
      );

  static Future<DownloadedRemoteAssistant?> checkForUpdate(
    Assistant assistant, {
    AssistantCatalogService? catalogService,
  }) async {
    final catalogUrl = assistant.remoteCatalogUrl;
    final service = catalogService ?? AssistantCatalogService();
    try {
      if (catalogUrl != null && catalogUrl.isNotEmpty) {
        final catalog = await service.fetchCatalog(catalogUrl);
        final entry = catalog.assistants
            .where((item) => item.id == assistant.remoteAssistantId)
            .firstOrNull;
        if (entry == null) return null;
        final remote = await service.fetchCatalogEntry(
          catalogUrl: catalogUrl,
          entry: entry,
        );
        if (remote.definition.version == assistant.remoteVersion &&
            remote.sha256 == assistant.remoteSha256) {
          return null;
        }
        return remote;
      }

      final fileUrl = assistant.remoteFileUrl;
      if (fileUrl == null || fileUrl.isEmpty) return null;
      final remote = await service.fetchDirectAssistant(fileUrl);
      if (remote.definition.id != assistant.remoteAssistantId) {
        throw const FormatException(
            'Remote assistant id changed unexpectedly.');
      }
      if (remote.definition.version == assistant.remoteVersion &&
          remote.sha256 == assistant.remoteSha256) {
        return null;
      }
      return remote;
    } finally {
      if (catalogService == null) service.close();
    }
  }
}
