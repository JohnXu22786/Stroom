import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'apkg_result.dart';

/// Exports Stroom's Anki collection to the .apkg format.
///
/// .apkg is a ZIP archive containing:
/// - `collection.anki2`  — SQLite database (same schema as Anki)
/// - `media`             — JSON file mapping filenames to sha1 hashes
///
/// Media files are not yet supported; they are exported with an empty `media` JSON.
class AnkiApkgExporter {
  /// Export the Anki database at [dbPath] to an .apkg file.
  ///
  /// Returns the path of the created .apkg file.
  static Future<String> export({
    String? dbPath,
    @visibleForTesting Future<void> Function(File, List<int>)? writeBytes,
    @visibleForTesting DateTime Function()? clock,
    @visibleForTesting Future<void> Function(Database, String)? vacuumInto,
    @visibleForTesting
    Future<List<Map<String, Object?>>> Function(DatabaseExecutor, String)?
        tableXInfo,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final src = dbPath ?? p.join(docsDir.path, 'collection.anki2');

    bool sourceExists;
    try {
      sourceExists = File(src).existsSync();
    } catch (_) {
      throw AnkiApkgException.unexpectedError(src);
    }
    if (!sourceExists) {
      throw AnkiApkgException.targetDatabaseMissing(src);
    }

    // SQLite must make the copy so committed WAL pages and active transactions
    // are handled using the database's locking and snapshot semantics.
    Directory? snapshotDir;
    late final List<int> dbBytes;
    try {
      snapshotDir = await Directory.systemTemp.createTemp(
        'stroom_anki_snapshot_',
      );
      final snapshotPath = p.join(snapshotDir.path, 'collection.anki2');
      final sourceDb = await openDatabase(src, singleInstance: false);
      try {
        try {
          await (vacuumInto ??
              (db, path) =>
                  db.execute('VACUUM INTO ?', [path]))(sourceDb, snapshotPath);
        } catch (_) {
          final partialSnapshot = File(snapshotPath);
          if (await partialSnapshot.exists()) await partialSnapshot.delete();
          await _copySqliteSnapshot(
            sourceDb,
            snapshotPath,
            tableXInfo: tableXInfo,
          );
        }
      } finally {
        await sourceDb.close();
      }
      dbBytes = await File(snapshotPath).readAsBytes();
    } catch (_) {
      throw AnkiApkgException.unexpectedError(src);
    } finally {
      if (snapshotDir != null) {
        try {
          await snapshotDir.delete(recursive: true);
        } catch (_) {
          // Preserve the export result if temporary snapshot cleanup fails.
        }
      }
    }

    // Build the ZIP archive
    final archive = Archive();

    // 1. Add collection.anki2
    archive.addFile(ArchiveFile('collection.anki2', dbBytes.length, dbBytes));

    // 2. Add media map (empty for now — no media support)
    final mediaJson = jsonEncode(<String, String>{});
    final mediaBytes = utf8.encode(mediaJson);
    archive.addFile(ArchiveFile('media', mediaBytes.length, mediaBytes));

    // 3. Compress as ZIP
    late final List<int> encoded;
    try {
      encoded = ZipEncoder().encode(archive);
    } catch (_) {
      throw AnkiApkgException.unexpectedError(src);
    }
    // Write to downloads directory
    final dlDir = await getApplicationDocumentsDirectory();
    final timestamp = (clock ?? DateTime.now)().toIso8601String().replaceAll(
          RegExp(r'[:.]'),
          '-',
        );
    final fileStem = p.join(dlDir.path, 'stroom_anki_$timestamp');
    String? outPath;
    File? reservationFile;
    Directory? tempDir;
    try {
      // A sidecar reservation coordinates exporters without exposing an
      // incomplete .apkg at its final path. Rename publishes the staged file.
      for (var suffix = 0; outPath == null; suffix++) {
        final candidatePath = '$fileStem${suffix == 0 ? '' : '_$suffix'}.apkg';
        final candidateReservation = File('$candidatePath.reserve');
        try {
          await candidateReservation.create(exclusive: true);
        } on FileSystemException catch (error) {
          final errorCode = error.osError?.errorCode;
          final alreadyExists =
              errorCode == 17 || errorCode == 80 || errorCode == 183;
          if (!alreadyExists && !await candidateReservation.exists()) rethrow;
          continue;
        }

        if (await File(candidatePath).exists()) {
          await candidateReservation.delete();
          continue;
        }
        outPath = candidatePath;
        reservationFile = candidateReservation;
      }

      tempDir = await Directory(dlDir.path).createTemp('.stroom_anki_export_');
      final tempFile = File(p.join(tempDir.path, 'export.apkg.part'));
      await (writeBytes ?? (file, bytes) => file.writeAsBytes(bytes))(
        tempFile,
        encoded,
      );
      await tempFile.rename(outPath);
    } catch (_) {
      throw AnkiApkgException.unexpectedError(outPath ?? fileStem);
    } finally {
      if (reservationFile != null) {
        try {
          await reservationFile.delete();
        } catch (_) {
          // Preserve the export result if reservation cleanup fails.
        }
      }
      if (tempDir != null) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {
          // Preserve the export result if staging cleanup fails.
        }
      }
    }

    return outPath;
  }

  /// Copies schema and rows within one SQLite read transaction when the
  /// platform's SQLite predates `VACUUM INTO`.
  static Future<void> _copySqliteSnapshot(
    Database sourceDb,
    String snapshotPath, {
    Future<List<Map<String, Object?>>> Function(DatabaseExecutor, String)?
        tableXInfo,
  }) async {
    final snapshotDb = await openDatabase(snapshotPath, singleInstance: false);
    try {
      await sourceDb.transaction((sourceTxn) async {
        final userVersion = await sourceTxn.rawQuery('PRAGMA user_version');
        final version = (userVersion.single['user_version'] as num).toInt();
        await snapshotDb.execute('PRAGMA user_version = $version');
        final schemaRows = await sourceTxn.rawQuery('''
          SELECT type, name, sql
          FROM sqlite_master
          WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%'
          ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END, rowid
        ''');
        final tables =
            schemaRows.where((row) => row['type'] == 'table').toList();

        await snapshotDb.execute('PRAGMA foreign_keys = OFF');
        await snapshotDb.transaction((snapshotTxn) async {
          for (final table in tables) {
            await snapshotTxn.execute(table['sql'] as String);
          }
          for (final table in tables) {
            final name = table['name'] as String;
            final tableSql = table['sql'] as String;
            final quotedName = '"${name.replaceAll('"', '""')}"';
            final columnInfo = await sourceTxn.rawQuery(
              'PRAGMA table_info($quotedName)',
            );
            List<Map<String, Object?>> extendedColumnInfo;
            try {
              extendedColumnInfo = await (tableXInfo ??
                  (txn, tableName) =>
                      txn.rawQuery('PRAGMA table_xinfo($tableName)'))(
                sourceTxn,
                quotedName,
              );
            } catch (_) {
              extendedColumnInfo = [];
            }
            final columnNames =
                (extendedColumnInfo.isEmpty ? columnInfo : extendedColumnInfo)
                    .map((column) => (column['name'] as String).toLowerCase())
                    .toSet();
            final insertableColumnNames = columnInfo
                .map((column) => (column['name'] as String).toLowerCase())
                .toSet();
            final primaryKeyColumns = columnInfo
                .where((column) => (column['pk'] as num).toInt() > 0)
                .toList();
            final hasIntegerPrimaryKey = primaryKeyColumns.length == 1 &&
                primaryKeyColumns.single['type'].toString().toUpperCase() ==
                    'INTEGER';
            final schemaTokens = _sqliteSchemaTokens(tableSql);
            final hasRowId = !_hasSqlTokenSequence(
              schemaTokens,
              ['WITHOUT', 'ROWID'],
            );
            final integerPrimaryKeyAliasesRowId = hasIntegerPrimaryKey &&
                !_hasSqlTokenSequence(
                  schemaTokens,
                  ['INTEGER', 'PRIMARY', 'KEY', 'DESC'],
                );
            String? rowIdColumn;
            if (hasRowId && !integerPrimaryKeyAliasesRowId) {
              for (final alias in ['rowid', '_rowid_', 'oid']) {
                if (!columnNames.contains(alias)) {
                  rowIdColumn = alias;
                  break;
                }
              }
              if (rowIdColumn == null) {
                throw StateError('Cannot preserve rowids in table $name');
              }
            }
            var rowIdResultColumn = 'stroom_snapshot_rowid';
            var markerSuffix = 0;
            while (columnNames.contains(rowIdResultColumn)) {
              markerSuffix++;
              rowIdResultColumn = 'stroom_snapshot_rowid_$markerSuffix';
            }
            final rowIdSelection = rowIdColumn == null
                ? ''
                : '$rowIdColumn AS $rowIdResultColumn, ';
            final rows = await sourceTxn.rawQuery(
              'SELECT $rowIdSelection* FROM $quotedName',
            );
            for (final row in rows) {
              final values = Map<String, Object?>.fromEntries(
                row.entries.where(
                  (entry) =>
                      insertableColumnNames.contains(entry.key.toLowerCase()),
                ),
              );
              if (rowIdColumn != null) {
                values[rowIdColumn] = row[rowIdResultColumn];
              }
              await snapshotTxn.insert(name, values);
            }
          }
          for (final object in schemaRows.where(
            (row) => row['type'] != 'table',
          )) {
            await snapshotTxn.execute(object['sql'] as String);
          }

          final hasSequence = await sourceTxn.rawQuery(
            "SELECT 1 FROM sqlite_master WHERE name = 'sqlite_sequence' LIMIT 1",
          );
          if (hasSequence.isNotEmpty) {
            final sequenceRows = await sourceTxn.rawQuery(
              'SELECT name, seq FROM sqlite_sequence',
            );
            for (final row in sequenceRows) {
              await snapshotTxn.rawDelete(
                'DELETE FROM sqlite_sequence WHERE name = ?',
                [row['name']],
              );
              await snapshotTxn.rawInsert(
                'INSERT INTO sqlite_sequence (name, seq) VALUES (?, ?)',
                [row['name'], row['seq']],
              );
            }
          }
        });
      });
    } finally {
      await snapshotDb.close();
    }
  }

  static bool _hasSqlTokenSequence(List<String> tokens, List<String> pattern) {
    for (var start = 0; start <= tokens.length - pattern.length; start++) {
      var matches = true;
      for (var offset = 0; offset < pattern.length; offset++) {
        if (tokens[start + offset] != pattern[offset]) {
          matches = false;
          break;
        }
      }
      if (matches) return true;
    }
    return false;
  }

  /// Returns unquoted SQL keywords and punctuation while skipping comments.
  /// Quoted strings and identifiers become a separator so their contents do
  /// not accidentally match schema keywords.
  static List<String> _sqliteSchemaTokens(String sql) {
    final tokens = <String>[];
    for (var index = 0; index < sql.length;) {
      final character = sql[index];
      if (character.trim().isEmpty) {
        index++;
        continue;
      }
      if (character == '-' && index + 1 < sql.length && sql[index + 1] == '-') {
        index += 2;
        while (index < sql.length && sql[index] != '\n') {
          index++;
        }
        continue;
      }
      if (character == '/' && index + 1 < sql.length && sql[index + 1] == '*') {
        index += 2;
        while (index < sql.length) {
          if (index + 1 < sql.length &&
              sql[index] == '*' &&
              sql[index + 1] == '/') {
            index += 2;
            break;
          }
          index++;
        }
        continue;
      }
      if (character == "'" ||
          character == '"' ||
          character == '`' ||
          character == '[') {
        final closing = character == '[' ? ']' : character;
        index++;
        while (index < sql.length) {
          if (sql[index] == closing) {
            if (index + 1 < sql.length && sql[index + 1] == closing) {
              index += 2;
              continue;
            }
            index++;
            break;
          }
          index++;
        }
        tokens.add('<quoted>');
        continue;
      }
      if (_isSqlWordCharacter(character)) {
        final start = index;
        while (index < sql.length && _isSqlWordCharacter(sql[index])) {
          index++;
        }
        tokens.add(sql.substring(start, index).toUpperCase());
        continue;
      }
      tokens.add(character);
      index++;
    }
    return tokens;
  }

  static bool _isSqlWordCharacter(String character) =>
      RegExp(r'[A-Za-z0-9_$]').hasMatch(character);
}
