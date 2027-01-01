import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:yaml/yaml.dart';

import '../models/local_skill.dart';
import 'builtin_skills.dart';

const _storageKey = 'local_skill_library_v1';
const _backupPrefix = 'local_skill_library_backup_';
const _maxLibraryBackups = 3;

class SkillImportPreview {
  final String name;
  final String description;
  final String body;
  final List<String> warnings;

  const SkillImportPreview({
    required this.name,
    required this.description,
    required this.body,
    this.warnings = const [],
  });
}

/// Versioned local storage for reusable skills.
class SkillLibrary {
  SkillLibrary._();
  static final SkillLibrary instance = SkillLibrary._();
  Future<void>? _tail;

  Future<List<LocalSkill>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['skills'] is! List) {
      throw const FormatException('Unsupported local skill library data.');
    }
    final skills = (decoded['skills'] as List)
        .map((row) => LocalSkill.fromMap(Map<String, Object?>.from(row as Map)))
        .toList(growable: false);
    final ids = <String>{};
    final names = <String>{};
    for (final skill in skills) {
      _validate(
        skill.name,
        skill.description,
        skill.body,
        requireDescription: false,
      );
      if (BuiltinSkills.contains(skill.id) ||
          !ids.add(skill.id) ||
          !names.add(skill.name.toLowerCase())) {
        throw const FormatException('Duplicate skill ID or name in library.');
      }
    }
    return skills;
  }

  /// Reads only the fields needed to discover skills in pickers and tool
  /// definitions. Call [list] or [SkillToolService.bodyFor] after selection.
  Future<List<LocalSkillDescriptor>> catalog() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['skills'] is! List) {
      throw const FormatException('Unsupported local skill library data.');
    }
    final descriptors = <LocalSkillDescriptor>[];
    final ids = <String>{};
    final names = <String>{};
    for (final rawSkill in decoded['skills'] as List) {
      if (rawSkill is! Map) {
        throw const FormatException('Invalid local skill library entry.');
      }
      final skill = Map<String, Object?>.from(rawSkill);
      final id = skill['id'];
      final name = skill['name'];
      final description = skill['description'];
      if (id is! String ||
          BuiltinSkills.contains(id) ||
          !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$').hasMatch(id) ||
          name is! String ||
          name.trim().isEmpty ||
          name.trim().length > 120 ||
          name.contains('/') ||
          name.contains('\\') ||
          description is! String ||
          description.length > 500 ||
          !ids.add(id) ||
          !names.add(name.toLowerCase())) {
        throw const FormatException('Invalid local skill catalog entry.');
      }
      descriptors.add(
        LocalSkillDescriptor(
          id: id,
          name: name.trim(),
          description: description.trim(),
        ),
      );
    }
    return descriptors;
  }

  /// Reads the complete body only after a specific skill has been selected.
  Future<LocalSkill?> getById(String id) async {
    if (BuiltinSkills.contains(id)) return null;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['skills'] is! List) {
      throw const FormatException('Unsupported local skill library data.');
    }
    for (final row in decoded['skills'] as List) {
      if (row is! Map || row['id'] != id) continue;
      final skill = LocalSkill.fromMap(Map<String, Object?>.from(row));
      _validate(
        skill.name,
        skill.description,
        skill.body,
        requireDescription: false,
      );
      return skill;
    }
    return null;
  }

  Future<LocalSkill> create({
    required String name,
    required String description,
    required String body,
    bool defaultAllAssistants = true,
  }) async {
    _validate(name, description, body);
    late LocalSkill created;
    await _mutate((skills) {
      _ensureUniqueName(skills, name.trim());
      created = LocalSkill(
        id: const Uuid().v4(),
        name: name.trim(),
        description: description.trim(),
        body: _normalizeLines(body),
        defaultAllAssistants: defaultAllAssistants,
      );
      skills.add(created);
    });
    return created;
  }

  Future<LocalSkill> update(
    String id, {
    required String name,
    required String description,
    required String body,
  }) async {
    _validate(name, description, body);
    late LocalSkill updated;
    await _mutate((skills) {
      final index = skills.indexWhere((skill) => skill.id == id);
      if (index < 0) throw StateError('Skill not found: $id');
      _ensureUniqueName(skills, name.trim(), exceptId: id);
      updated = LocalSkill(
        id: id,
        name: name.trim(),
        description: description.trim(),
        body: _normalizeLines(body),
        revision: skills[index].revision + 1,
        defaultAllAssistants: skills[index].defaultAllAssistants,
      );
      skills[index] = updated;
    });
    return updated;
  }

  Future<LocalSkill> duplicate(String id, {String? name}) async {
    final original = (await list())
        .where((skill) => skill.id == id)
        .firstOrNull;
    if (original == null) throw StateError('Skill not found: $id');
    final baseName = name?.trim().isNotEmpty == true
        ? name!.trim()
        : '${original.name} copy';
    final skills = await list();
    var availableName = baseName;
    var suffix = 2;
    while (skills.any(
      (skill) => skill.name.toLowerCase() == availableName.toLowerCase(),
    )) {
      availableName = '$baseName $suffix';
      suffix++;
    }
    return create(
      name: availableName,
      description: original.description,
      body: original.body,
    );
  }

  Future<void> delete(String id) async {
    await _mutate((skills) {
      final index = skills.indexWhere((skill) => skill.id == id);
      if (index < 0) throw StateError('Skill not found: $id');
      skills.removeAt(index);
    });
  }

  Future<List<String>> backupKeys() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs
        .getKeys()
        .where((key) => key.startsWith(_backupPrefix))
        .toList()
      ..sort();
  }

  Future<List<LocalSkill>> readBackup(String key) async {
    if (!key.startsWith(_backupPrefix)) {
      throw ArgumentError.value(key, 'key', 'Not a skill library backup.');
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null) throw StateError('Skill library backup is unavailable.');
    return _decodeLibrary(raw);
  }

  Future<void> restoreBackup(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (!key.startsWith(_backupPrefix) || raw == null) {
      throw StateError('Skill library backup is unavailable.');
    }
    _decodeLibrary(raw);
    await _serialize(() => _writeLibrary(raw));
  }

  static SkillImportPreview parseSkillMarkdown(String source) {
    if (source.startsWith('\uFEFF')) {
      throw const FormatException(
        'SKILL.md must not contain a byte-order mark.',
      );
    }
    final normalized = _normalizeLines(source);
    if (normalized.length > 120000) {
      throw const FormatException(
        'SKILL.md is larger than the 120000 character limit.',
      );
    }
    final lines = normalized.split('\n');
    if (lines.isEmpty || lines.first.trim() != '---') {
      throw const FormatException(
        'SKILL.md must start with YAML front matter.',
      );
    }
    final end = lines.indexWhere((line) => line.trim() == '---', 1);
    if (end < 0) {
      throw const FormatException('YAML front matter is not closed.');
    }
    final Object? metadata;
    try {
      metadata = loadYaml(lines.sublist(1, end).join('\n'));
    } on YamlException catch (error) {
      throw FormatException('Invalid SKILL.md YAML: ${error.message}');
    }
    if (metadata is! YamlMap) {
      throw const FormatException(
        'SKILL.md front matter must be a YAML object.',
      );
    }
    final name = metadata['name'];
    final description = metadata['description'];
    if (name is! String || description is! String) {
      throw const FormatException(
        'SKILL.md must include text name and description fields.',
      );
    }
    final body = lines.skip(end + 1).join('\n').trim();
    _validate(name, description, body);
    final warnings = <String>[];
    final unsupported = metadata.keys
        .where((key) => key != 'name' && key != 'description')
        .map((key) => key.toString())
        .toList();
    if (unsupported.isNotEmpty) {
      warnings.add(
        'Unsupported front matter fields will be ignored: ${unsupported.join(', ')}.',
      );
    }
    if (RegExp(
      r'\b(scripts|references|assets)/',
      caseSensitive: false,
    ).hasMatch(body)) {
      warnings.add(
        'Referenced resource files are not imported with this single-file format.',
      );
    }
    if (RegExp(
      r'```(?:sh|bash|zsh|shell|python|python3|javascript|js|node|ruby|powershell|ps1|bat|cmd)(?:\s|\n)',
      caseSensitive: false,
    ).hasMatch(body)) {
      warnings.add(
        'Shell examples are retained as text and will never be executed.',
      );
    }
    return SkillImportPreview(
      name: name.trim(),
      description: description.trim(),
      body: body,
      warnings: warnings,
    );
  }

  static String toSkillMarkdown(LocalSkill skill) =>
      '---\nname: ${jsonEncode(skill.name)}\ndescription: ${jsonEncode(skill.description)}\n---\n\n${skill.body}\n';

  Future<void> _mutate(void Function(List<LocalSkill>) change) {
    return _serialize(() async {
      final skills = (await list()).toList();
      change(skills);
      await _writeLibrary(
        jsonEncode({
          'version': 1,
          'skills': skills.map((skill) => skill.toMap()).toList(),
        }),
      );
    });
  }

  Future<void> _serialize(Future<void> Function() work) {
    final operation = (_tail ?? Future<void>.value()).then((_) => work());
    final queueBarrier = operation.then<void>(
      (_) {},
      onError: (Object error) {},
    );
    _tail = queueBarrier;
    queueBarrier.then((_) {
      if (identical(_tail, queueBarrier)) _tail = null;
    });
    return operation;
  }

  Future<void> _writeLibrary(String nextRaw) async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_storageKey);
    if (previous != null) {
      final key = '$_backupPrefix${DateTime.now().microsecondsSinceEpoch}';
      final backedUp = await prefs.setString(key, previous);
      if (!backedUp || prefs.getString(key) != previous) {
        throw StateError('Could not safely back up the current skill library.');
      }
      final keys = await backupKeys();
      for (final stale in keys.take(
        (keys.length - _maxLibraryBackups).clamp(0, keys.length),
      )) {
        await prefs.remove(stale);
      }
    }
    final saved = await prefs.setString(_storageKey, nextRaw);
    if (!saved || prefs.getString(_storageKey) != nextRaw) {
      final restored = previous == null
          ? await prefs.remove(_storageKey) &&
                prefs.getString(_storageKey) == null
          : await prefs.setString(_storageKey, previous) &&
                prefs.getString(_storageKey) == previous;
      if (!restored) {
        throw StateError(
          'Saving failed and the previous library could not be restored; a backup remains available.',
        );
      }
      throw StateError('Could not save the local skill library.');
    }
  }

  static List<LocalSkill> _decodeLibrary(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['skills'] is! List) {
      throw const FormatException('Invalid skill library backup.');
    }
    final skills = (decoded['skills'] as List)
        .map((row) => LocalSkill.fromMap(Map<String, Object?>.from(row as Map)))
        .toList();
    final ids = <String>{};
    final names = <String>{};
    for (final skill in skills) {
      _validate(
        skill.name,
        skill.description,
        skill.body,
        requireDescription: false,
      );
      if (BuiltinSkills.contains(skill.id) ||
          !ids.add(skill.id) ||
          !names.add(skill.name.toLowerCase())) {
        throw const FormatException('Duplicate skill ID or name in backup.');
      }
    }
    return skills;
  }

  static String _normalizeLines(String value) =>
      value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  static void _validate(
    String name,
    String description,
    String body, {
    bool requireDescription = true,
  }) {
    final cleanName = name.trim();
    if (cleanName.isEmpty ||
        cleanName.length > 120 ||
        cleanName.contains('/') ||
        cleanName.contains('\\') ||
        RegExp(r'[\x00-\x1F]').hasMatch(cleanName)) {
      throw ArgumentError(
        'Skill name must contain 1–120 characters and no path separators.',
      );
    }
    if ((requireDescription && description.trim().isEmpty) ||
        description.trim().length > 500) {
      throw ArgumentError('Skill description must contain 1–500 characters.');
    }
    if (body.trim().isEmpty || body.length > 100000) {
      throw ArgumentError('Skill body must contain 1–100000 characters.');
    }
  }

  static void _ensureUniqueName(
    List<LocalSkill> skills,
    String name, {
    String? exceptId,
  }) {
    if (skills.any(
      (skill) =>
          skill.id != exceptId &&
          skill.name.toLowerCase() == name.toLowerCase(),
    )) {
      throw StateError('A skill named "$name" already exists.');
    }
  }
}
