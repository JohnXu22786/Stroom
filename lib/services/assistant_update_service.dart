import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/assistant.dart';
import '../models/remote_assistant_catalog.dart';
import 'chat_adapter.dart' show AvailableModel;
import 'assistant_catalog_service.dart';

class AssistantUpdateService {
  static String promptFingerprint(String prompt) =>
      sha256.convert(utf8.encode(prompt)).toString();

  /// Compares SemVer precedence, including prereleases and ignoring build data.
  /// Invalid versions are incomparable and therefore never trigger updates.
  static int? compareVersions(String current, String candidate) {
    final pattern = RegExp(
      r'^[v=]?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$',
    );
    final a = pattern.firstMatch(current.trim());
    final b = pattern.firstMatch(candidate.trim());
    if (a == null ||
        b == null ||
        !_validPrerelease(a.group(4)) ||
        !_validPrerelease(b.group(4)) ||
        !_validBuild(a.group(5)) ||
        !_validBuild(b.group(5))) return null;
    for (var i = 1; i <= 3; i++) {
      final comparison =
          BigInt.parse(a.group(i)!).compareTo(BigInt.parse(b.group(i)!)).sign;
      if (comparison != 0) return comparison;
    }
    final aPrerelease = a.group(4);
    final bPrerelease = b.group(4);
    if (aPrerelease == null || bPrerelease == null) {
      if (aPrerelease == bPrerelease) return 0;
      return aPrerelease == null ? 1 : -1;
    }
    final aParts = aPrerelease.split('.');
    final bParts = bPrerelease.split('.');
    for (var i = 0; i < aParts.length && i < bParts.length; i++) {
      final left = aParts[i];
      final right = bParts[i];
      final leftNumber = RegExp(r'^\d+$').hasMatch(left);
      final rightNumber = RegExp(r'^\d+$').hasMatch(right);
      final comparison = leftNumber && rightNumber
          ? _compareNumericIdentifiers(left, right)
          : leftNumber
              ? -1
              : rightNumber
                  ? 1
                  : left.compareTo(right).sign;
      if (comparison != 0) return comparison;
    }
    return aParts.length.compareTo(bParts.length).sign;
  }

  static bool promptWasEdited(Assistant assistant) {
    final baseline = assistant.remotePromptFingerprint;
    return baseline == null || baseline != promptFingerprint(assistant.prompt);
  }

  static bool requiresOfficialUpdateConfirmation({
    required String? currentVersion,
    required String candidateVersion,
    required bool promptChanged,
    required bool hasTrustedBaseline,
    required bool promptEdited,
  }) {
    if (!promptChanged) return false;
    if (currentVersion == null) return true;
    return compareVersions(currentVersion, candidateVersion) == -1 &&
        (promptEdited || !hasTrustedBaseline);
  }

  static bool isHigherVersion(
    String? currentVersion,
    String candidateVersion,
  ) =>
      currentVersion != null &&
      compareVersions(currentVersion, candidateVersion) == -1;

  static bool isOfficialVersionSuppressed(
    String? suppressedVersion,
    String candidateVersion,
  ) =>
      suppressedVersion != null &&
      compareVersions(suppressedVersion, candidateVersion) != -1;

  static bool _validPrerelease(String? prerelease) {
    if (prerelease == null) return true;
    final identifiers = prerelease.split('.');
    return identifiers.every(
      (identifier) =>
          identifier.isNotEmpty &&
          !(RegExp(r'^\d+$').hasMatch(identifier) &&
              identifier.length > 1 &&
              identifier.startsWith('0')),
    );
  }

  static bool _validBuild(String? build) =>
      build == null ||
      build.split('.').every((identifier) => identifier.isNotEmpty);

  static int _compareNumericIdentifiers(String left, String right) {
    final normalizedLeft = left.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final normalizedRight = right.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final lengthComparison = normalizedLeft.length.compareTo(
      normalizedRight.length,
    );
    return lengthComparison != 0
        ? lengthComparison
        : normalizedLeft.compareTo(normalizedRight).sign;
  }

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
        if (!_hasUpdate(assistant, remote)) {
          return null;
        }
        return remote;
      }

      final fileUrl = assistant.remoteFileUrl;
      if (fileUrl == null || fileUrl.isEmpty) return null;
      final remote = await service.fetchDirectAssistant(fileUrl);
      if (remote.definition.id != assistant.remoteAssistantId) {
        throw const FormatException(
          'Remote assistant id changed unexpectedly.',
        );
      }
      if (!_hasUpdate(assistant, remote)) {
        return null;
      }
      return remote;
    } finally {
      if (catalogService == null) service.close();
    }
  }

  static bool _hasUpdate(
    Assistant assistant,
    DownloadedRemoteAssistant remote,
  ) {
    final comparison = assistant.remoteVersion == null
        ? (compareVersions(
                  remote.definition.version,
                  remote.definition.version,
                ) ==
                0
            ? -1
            : null)
        : compareVersions(assistant.remoteVersion!, remote.definition.version);
    if (comparison == null || comparison > 0) return false;
    if (comparison < 0) return true;
    final sourceFingerprint = promptFingerprint(remote.definition.prompt);
    final localBaseline = assistant.remotePromptFingerprint ??
        promptFingerprint(assistant.prompt);
    return sourceFingerprint != localBaseline;
  }
}
