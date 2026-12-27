import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const _preferencesFileName = 'shared_preferences.json';

// Serialize mutations before starting their worker isolates. Otherwise each
// isolate can read the same old file and overwrite another isolate's update.
Future<void> _lastMutation = Future<void>.value();

/// The Linux plugin caches and rewrites the entire file, which can discard
/// migration records written after the cache was loaded. Use the same queued
/// read-modify-write operations for the legacy API and startup migrations.
void installLinuxPreferencesStore() {
  SharedPreferencesStorePlatform.instance = _LinuxPreferencesStore();
}

class _LinuxPreferencesStore extends SharedPreferencesStorePlatform {
  @override
  Future<Map<String, Object>> getAll() async {
    final directory = await getApplicationSupportDirectory();
    final filePath = p.join(directory.path, _preferencesFileName);
    return Isolate.run(() async {
      final values = await _readAllValuesFromFile(filePath);
      return {
        for (final entry in values.entries)
          if (entry.key.startsWith('flutter.') && entry.value != null)
            entry.key: entry.value!,
      };
    });
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    await writeValue(key, value);
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    await removeValue(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    final directory = await getApplicationSupportDirectory();
    final filePath = p.join(directory.path, _preferencesFileName);
    await _serializeMutation(() => Isolate.run(() async {
          final values = await _readAllValuesFromFile(filePath);
          values.removeWhere((key, _) => key.startsWith('flutter.'));
          await _writePreferencesAtomically(File(filePath), values);
        }));
    return true;
  }
}

/// Reads selected values from the same JSON file used by the Linux and
/// Windows shared_preferences implementations.
Future<Map<String, Object?>> readValues(Set<String> keys) async {
  final directory = await getApplicationSupportDirectory();
  final filePath = p.join(directory.path, _preferencesFileName);
  return Isolate.run(() => _readValuesFromFile(filePath, keys.toList()));
}

/// Returns preference names for quarantine pruning without transferring their
/// values out of the worker isolate.
Future<Set<String>> readKeys() async {
  final directory = await getApplicationSupportDirectory();
  final filePath = p.join(directory.path, _preferencesFileName);
  return Isolate.run(() => _readKeysFromFile(filePath));
}

/// Writes one legacy preference without decoding the file on the UI isolate.
Future<void> writeValue(String key, Object value) async {
  final directory = await getApplicationSupportDirectory();
  final filePath = p.join(directory.path, _preferencesFileName);
  await _serializeMutation(
    () => Isolate.run(() => _writeValueToFile(filePath, key, value)),
  );
}

/// Removes one key while preserving every other legacy preference.
Future<void> removeValue(String key) async {
  final directory = await getApplicationSupportDirectory();
  final filePath = p.join(directory.path, _preferencesFileName);
  await _serializeMutation(
    () => Isolate.run(() => _removeValueFromFile(filePath, key)),
  );
}

Future<void> _serializeMutation(Future<void> Function() mutation) {
  final result = _lastMutation.then((_) => mutation());
  // Keep later mutations usable after one failed write while still returning
  // that failure to its caller.
  _lastMutation = result.catchError((Object _) {});
  return result;
}

Future<Map<String, Object?>> _readValuesFromFile(
  String filePath,
  List<String> requestedKeys,
) async {
  final preferences = await _readAllValuesFromFile(filePath);
  return {
    for (final key in requestedKeys)
      if (preferences.containsKey(key)) key: preferences[key],
  };
}

Future<Map<String, Object?>> _readAllValuesFromFile(String filePath) async {
  final file = File(filePath);
  if (!await file.exists()) return {};

  final content = await file.readAsString();
  if (content.isEmpty) return {};

  final decoded = jsonDecode(content);
  if (decoded is! Map) {
    throw const FormatException(
      'Expected the shared preferences file to contain a JSON object.',
    );
  }

  return Map<String, Object?>.from(decoded);
}

Future<Set<String>> _readKeysFromFile(String filePath) async =>
    (await _readAllValuesFromFile(filePath)).keys.toSet();

Future<void> _writeValueToFile(
  String filePath,
  String key,
  Object value,
) async {
  final file = File(filePath);
  final preferences = await _readAllValuesFromFile(filePath);
  preferences[key] = value;
  await _writePreferencesAtomically(file, preferences);
}

Future<void> _removeValueFromFile(String filePath, String key) async {
  final file = File(filePath);
  if (!await file.exists()) return;
  final preferences = await _readAllValuesFromFile(filePath);
  if (!preferences.containsKey(key)) return;

  preferences.remove(key);
  await _writePreferencesAtomically(file, preferences);
}

Future<void> _writePreferencesAtomically(
  File file,
  Map<String, Object?> preferences,
) async {
  await file.parent.create(recursive: true);
  final temporaryFile = File(
    '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    await temporaryFile.writeAsString(jsonEncode(preferences), flush: true);
    await temporaryFile.rename(file.path);
  } finally {
    if (await temporaryFile.exists()) {
      await temporaryFile.delete();
    }
  }
}
