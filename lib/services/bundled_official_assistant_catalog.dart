import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

import '../models/assistant.dart';
import '../models/remote_assistant_catalog.dart';

const String kBundledOfficialAssistantCatalogAsset =
    'assets/official_assistants/catalog.json';

class BundledOfficialAssistant {
  final String catalogId;
  final Assistant assistant;

  const BundledOfficialAssistant(this.catalogId, this.assistant);
}

/// Reads the versioned, offline-first official catalog bundled by the
/// stroom-prompts release. Entry file paths are relative to this asset folder.
Future<List<BundledOfficialAssistant>> loadBundledOfficialAssistantCatalog({
  AssetBundle? bundle,
}) async {
  final assets = bundle ?? rootBundle;
  final catalogText = await assets.loadString(
    kBundledOfficialAssistantCatalogAsset,
  );
  final catalog = RemoteAssistantCatalog.parse(catalogText);
  final result = <BundledOfficialAssistant>[];
  for (final entry in catalog.assistants) {
    if (entry.file.startsWith('/') || entry.file.contains('..')) {
      throw const FormatException('Official assistant asset path is invalid.');
    }
    final assetPath = 'assets/official_assistants/${entry.file}';
    final bytes = (await assets.load(assetPath)).buffer.asUint8List();
    final digest = sha256.convert(bytes).toString();
    if (digest != entry.sha256) {
      throw FormatException(
        'Official assistant asset hash mismatch: ${entry.id}',
      );
    }
    final definition = RemoteAssistantDefinition.parse(
      utf8.decode(bytes, allowMalformed: false),
      format: entry.format,
    );
    if (definition.id != entry.id ||
        definition.name != entry.name ||
        definition.description != entry.description ||
        definition.emoji != entry.emoji ||
        definition.version != entry.version) {
      throw FormatException(
        'Official assistant metadata mismatch: ${entry.id}',
      );
    }
    result.add(
      BundledOfficialAssistant(
        entry.id,
        Assistant(
          name: definition.name,
          prompt: definition.prompt,
          emoji: definition.emoji,
          description: definition.description,
          settings: definition.settings,
          defaultModelName: definition.defaultModelName,
          defaultModelId: definition.defaultModelId,
          defaultProviderName: definition.defaultProviderName,
          defaultToolNames: definition.defaultToolNames,
          remoteAssistantId: definition.id,
          remoteVersion: definition.version,
          remoteFormat: entry.format,
          remoteSha256: digest,
          official: true,
          officialCatalogId: entry.id,
        ),
      ),
    );
  }
  return result;
}
