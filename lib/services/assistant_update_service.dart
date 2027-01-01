import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/assistant.dart';
import '../models/local_skill.dart';
import '../models/remote_assistant_catalog.dart';
import 'assistant_catalog_service.dart';

class AssistantUpdateService {
  /// Automatic checks are opt-in per installed assistant. Manual checks can
  /// still call [checkForUpdate] regardless of this preference.
  static bool isSubscribed(Assistant assistant) =>
      assistant.remoteUpdatePolicy == 'notify' ||
      assistant.remoteUpdatePolicy == 'automatic' ||
      (assistant.official && assistant.remoteUpdatePolicy == null);

  static bool shouldCheckOnOpen(Assistant assistant, {bool manual = false}) =>
      manual || isSubscribed(assistant);

  static bool shouldAutoApply({
    required Assistant assistant,
    required bool officialVersionIsHigher,
    required bool promptEdited,
    required bool promptChanged,
    required bool skillsChanged,
    bool manual = false,
  }) {
    if (manual || promptEdited || promptChanged || skillsChanged) return false;
    if (assistant.official) {
      return isSubscribed(assistant) && officialVersionIsHigher;
    }
    return assistant.remoteUpdatePolicy == 'automatic';
  }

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
    RemoteAssistantDefinition definition,
  ) =>
      definition.toAssistant();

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
    if (sourceFingerprint != localBaseline) return true;
    // Older imports may not have a digest baseline. Compare only skills that
    // carry the remote assistant identity; locally added skills have no
    // trusted source baseline and must not trigger the same prompt every time.
    if (assistant.remoteSha256 == null) {
      final remoteOwnedSkills = assistant.skills
          .where((skill) => skill.id.startsWith('assistant-'))
          .toList();
      if (remoteOwnedSkills.isEmpty) {
        return assistant.skills.isEmpty && remote.definition.skills.isNotEmpty;
      }
      return skillsChanged(remoteOwnedSkills, remote.definition.skills);
    }
    // Local assistant skills may be edited or added independently. When the
    // remote file is byte-for-byte unchanged, those local edits are not a new
    // source update and must not prompt on every open.
    if (remote.sha256 == assistant.remoteSha256) {
      return false;
    }
    return skillsChanged(assistant.skills, remote.definition.skills);
  }

  static bool skillsChanged(List<LocalSkill> left, List<LocalSkill> right) {
    if (left.length != right.length) return true;
    final leftByName = {
      for (final skill in left) skill.name.toLowerCase(): skill,
    };
    final rightByName = {
      for (final skill in right) skill.name.toLowerCase(): skill,
    };
    if (leftByName.length != rightByName.length) return true;
    for (final entry in leftByName.entries) {
      final other = rightByName[entry.key];
      final skill = entry.value;
      if (other == null ||
          skill.description != other.description ||
          skill.body != other.body) {
        return true;
      }
    }
    return false;
  }

  static String safetyReviewContent(String prompt, List<LocalSkill>? skills) {
    if (skills == null) return prompt;
    final skillContent = skills
        .map((skill) => '${skill.name}\n${skill.description}\n${skill.body}')
        .join('\n\n');
    return '$prompt\n\nAssistant-owned skills:\n$skillContent';
  }
}
