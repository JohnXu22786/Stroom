import 'dart:async';

import '../models/local_skill.dart';
import '../models/tool_call.dart';
import 'skill_library.dart';

const String kLoadSkillToolName = 'load_skill';

class SkillLoadResult {
  const SkillLoadResult(this.content, {required this.loaded});

  final String content;
  final bool loaded;
}

/// Defines and executes the read-only, request-scoped skill tool.
class SkillToolService {
  static const ToolDefinition definition = ToolDefinition(
    name: kLoadSkillToolName,
    description: 'Load the full instructions for one skill available to the current assistant. Call only when those instructions are relevant to the user request.',
    parameters: {
      'type': 'object',
      'properties': {
        'id': {
          'type': 'string',
          'description': 'The ID of an available skill.',
        },
      },
      'required': ['id'],
      'additionalProperties': false,
    },
  );

  static ToolDefinition definitionForSkills(List<LocalSkill> skills) {
    final available = skills
        .map((skill) => '${skill.id}: ${skill.name} — ${skill.description}')
        .join('\n');
    return ToolDefinition(
      name: kLoadSkillToolName,
      description: '${definition.description}\nAvailable skills:\n$available',
      parameters: {
        'type': 'object',
        'properties': {
          'id': {
            'type': 'string',
            'description': 'The ID of one skill in the available skills list.',
            'enum': skills.map((skill) => skill.id).toList(),
          },
        },
        'required': ['id'],
        'additionalProperties': false,
      },
    );
  }

  static Future<String> loadSkill(
    String id, {
    required Set<String> allowedIds,
    Set<String> manualIds = const {},
    required Set<String> loadedIds,
    Future<List<LocalSkill>> Function()? listSkills,
  }) async => (await loadSkillResult(
    id,
    allowedIds: allowedIds,
    manualIds: manualIds,
    loadedIds: loadedIds,
    listSkills: listSkills,
  )).content;

  static Future<SkillLoadResult> loadSkillResult(
    String id, {
    required Set<String> allowedIds,
    Set<String> manualIds = const {},
    required Set<String> loadedIds,
    Future<List<LocalSkill>> Function()? listSkills,
  }) async {
    if (id.isEmpty || !allowedIds.contains(id)) {
      return const SkillLoadResult(
        'Skill is not available to this assistant.',
        loaded: false,
      );
    }
    if (manualIds.contains(id)) {
      return const SkillLoadResult(
        'This skill was already included with the current message.',
        loaded: false,
      );
    }
    if (!loadedIds.add(id)) {
      return const SkillLoadResult(
        'This skill was already loaded in the current message.',
        loaded: false,
      );
    }
    final skills = await (listSkills ?? SkillLibrary.instance.list)();
    final skill = skills.where((candidate) => candidate.id == id).firstOrNull;
    return skill == null
        ? const SkillLoadResult('Skill is no longer available.', loaded: false)
        : SkillLoadResult(skill.body, loaded: true);
  }

  static String historySafeResult(String _) =>
      'Skill tool result omitted from chat history.';

  static const int maxManualPromptChars = 100000;

  static Map<String, dynamic> redactRequestBody(
    Map<String, dynamic> body,
    Iterable<String> skillContents,
  ) {
    final contents = skillContents
        .where((content) => content.isNotEmpty)
        .toList();
    Object? redact(Object? value) {
      if (value is String) {
        var redacted = value;
        for (final content in contents) {
          redacted = redacted.replaceAll(content, '[skill content redacted]');
        }
        return redacted;
      }
      if (value is List) return value.map(redact).toList();
      if (value is Map) {
        return value.map((key, child) => MapEntry(key, redact(child)));
      }
      return value;
    }

    return Map<String, dynamic>.from(redact(body) as Map);
  }

  static String formatManualPrompt(Map<String, String> bodies) {
    final prompt = bodies.entries
        .map((entry) => '## ${entry.key}\n${entry.value}')
        .join('\n\n');
    if (prompt.length > maxManualPromptChars) {
      throw ArgumentError('Selected skills exceed the request size limit.');
    }
    return prompt;
  }
}

/// Serializes model tool calls and enforces a per-message load and size cap.
class SkillToolRequestBudget {
  SkillToolRequestBudget({
    required this.allowedIds,
    required this.manualIds,
    required int initialChars,
    required this.maxChars,
    this.isSkillAllowed,
  }) : _charsUsed = initialChars;

  final Set<String> allowedIds;
  final Set<String> manualIds;
  final int maxChars;
  final Future<bool> Function(String id)? isSkillAllowed;
  final Set<String> _loadedIds = {};
  final Map<String, String> _loadedContents = {};
  int _charsUsed;
  int _loads = 0;
  Future<void> _tail = Future<void>.value();

  Future<String> load(String id) {
    final result = Completer<String>();
    _tail = _tail
        .then((_) async {
          if (_loads >= 4) {
            result.complete(
              'The skill load limit for this message was reached.',
            );
            return;
          }
          final allowedNow = isSkillAllowed == null
              ? allowedIds.contains(id)
              : await isSkillAllowed!(id);
          if (!allowedNow) {
            result.complete('Skill is not available to this assistant.');
            return;
          }
          final loadResult = await SkillToolService.loadSkillResult(
            id,
            allowedIds: {...allowedIds, id},
            manualIds: manualIds,
            loadedIds: _loadedIds,
          );
          if (!loadResult.loaded) {
            result.complete(loadResult.content);
            return;
          }
          final body = loadResult.content;
          if (_charsUsed + body.length > maxChars) {
            result.complete('The remaining skill content budget is too small.');
            return;
          }
          _loads++;
          _charsUsed += body.length;
          _loadedContents[id] = body;
          result.complete(body);
        })
        .catchError((Object _) {
          if (!result.isCompleted) {
            result.complete('Could not load this skill.');
          }
        });
    return result.future;
  }

  String? contentFor(String id) => _loadedContents[id];
}
