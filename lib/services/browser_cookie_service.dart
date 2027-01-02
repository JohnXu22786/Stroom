import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' hide Cookie;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'browser_profile_service.dart';
import 'storage_service.dart';
import 'operation_log.dart';
import '../utils/web_file_store.dart';

/// Service for managing browser cookie retention mode and persistence.
///
/// When retention mode is enabled, cookies and other browsing data
/// are persisted when the browser is closed, instead of being deleted.
/// The preference is stored in [SharedPreferences].
///
/// Actual cookie data is persisted to a JSON file (`browser_cookies.json`)
/// in the app documents directory, allowing cookies to survive browser
/// restarts when retention mode is enabled.
///
/// Platform note: [CookieManager.getAllCookies] is only implemented on
/// iOS/macOS by `flutter_inappwebview`. On Android/Windows the platform
/// throws [UnimplementedError], so this service falls back to enumerating
/// cookies per-domain for every host seen via [noteVisitedUrl] using
/// [CookieManager.getCookies].
class BrowserCookieService {
  BrowserCookieService._();

  static const String _retentionKey = 'browser_cookie_retention';
  static const String _cookiesFileName = 'browser_cookies.json';
  static const String _cookiesWebFileKey = '/$_cookiesFileName';
  // Keep pending callbacks rather than a completed Future tail, which can
  // retain the caller's async zone across independent operations.
  static final Queue<_QueuedRetentionOperation<dynamic>> _retentionOperations =
      Queue();
  static bool _isRunningRetentionOperation = false;
  static const String _backupRestorePendingKey =
      'browser_cookie_backup_restore_pending';

  /// The platform cookie facade used for all platform cookie operations.
  ///
  /// Overridable in tests (via [enableTestMode]) to exercise the platform
  /// branches — the per-domain fallback, the merged grouping, restore
  /// validation — without a device.
  @visibleForTesting
  static CookiePlatform cookiePlatform = _RealCookiePlatform();

  // ===========================================================================
  // Test mode support (in-memory store, no file I/O)
  // ===========================================================================

  static bool _testMode = false;
  static List<Map<String, dynamic>>? _testCookies;

  /// Enable in-memory test mode — all file operations use a [List] instead of
  /// actual file I/O. Call before any persistence operations in tests.
  ///
  /// The platform facade is replaced with a fake that behaves like Android
  /// (no [CookieManager.getAllCookies]) but accepts every mutation, so the
  /// platform branches stay exercisable. Override [cookiePlatform] per test
  /// for specific scenarios.
  static void enableTestMode() {
    _testMode = true;
    _testCookies = null;
    _visitedDomains.clear();
    _visitedUrls.clear();
    cookiePlatform = _AndroidLikeCookiePlatform();
  }

  /// Disable test mode and clear stored data.
  static void disableTestMode() {
    _testMode = false;
    _testCookies = null;
    _visitedDomains.clear();
    _visitedUrls.clear();
    cookiePlatform = _RealCookiePlatform();
  }

  // ===========================================================================
  // Visited-domain tracking
  // ===========================================================================

  /// Hosts visited in the current app session. Used to enumerate the cookies
  /// relevant to Stroom's built-in browser on platforms where
  /// [CookieManager.getAllCookies] is not implemented.
  static final Set<String> _visitedDomains = <String>{};

  /// Page URLs kept for the current browser session to discover path-scoped
  /// cookies on platforms that cannot enumerate the complete cookie store.
  static final Set<String> _visitedUrls = <String>{};

  /// Records the host and path of a visited page URL so its cookies can be
  /// persisted, displayed, and cleared on platforms without
  /// [CookieManager.getAllCookies].
  static void noteVisitedUrl(String url) {
    final uri = Uri.tryParse(url);
    final host = uri?.host;
    if (host == null || host.isEmpty) return;
    _visitedDomains.add(host);

    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      // Cookie paths do not include URL queries or fragments. Keep the origin
      // and path only; the set collapses repeated visits to the same path.
      final visitedUrl = '${uri.origin}${uri.path.isEmpty ? '/' : uri.path}';
      _visitedUrls.add(visitedUrl);
    }
  }

  /// The currently tracked visited hosts (test helper).
  @visibleForTesting
  static Set<String> get visitedDomainsForTest =>
      Set.unmodifiable(_visitedDomains);

  // ===========================================================================
  // Retention mode
  // ===========================================================================

  /// Returns whether cookie retention mode is currently enabled.
  static Future<bool> getRetentionMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_retentionKey) ?? false;
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.getRetentionMode error: $e');
      return false;
    }
  }

  /// Enables or disables cookie retention mode.
  static Future<void> setRetentionMode(bool enabled) async {
    await _serializeRetentionOperation(() => _writeRetentionMode(enabled));
  }

  static Future<void> _writeRetentionMode(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_retentionKey, enabled);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.setRetentionMode error: $e');
    }
  }

  /// Toggles the current retention mode and returns the new value.
  static Future<bool> toggleRetentionMode() async {
    return _serializeRetentionOperation(() async {
      final current = await getRetentionMode();
      final newValue = !current;
      await _writeRetentionMode(newValue);
      return newValue;
    });
  }

  /// Prepares the native cookie store before a newly created browser page
  /// makes its first request. Retained cookies are restored when enabled, as
  /// are cookies from an explicit backup import for one browser lifecycle.
  /// Otherwise both the native and persisted stores are cleared. Running this
  /// on page creation also handles launches where the previous process did not
  /// reach [handleBrowserClose]. On Web, where native cookie deletion is not
  /// implemented, the persisted store is cleared and navigation remains usable.
  static Future<bool> prepareForBrowserPageLoad() {
    return _serializeRetentionOperation(() async {
      try {
        await _removeGoogleSessionCookiesFromFile();
      } catch (_) {
        // A bad saved snapshot must not prevent the requested browser page
        // from loading. Restoration below is already best-effort.
        debugPrint(
          'BrowserCookieService.prepareForBrowserPageLoad could not scrub the saved cookie snapshot.',
        );
      }
      final retentionEnabled = await getRetentionMode();
      final backupRestorePending = await hasBackupRestorePending();
      if (retentionEnabled || backupRestorePending) {
        // Page-load restoration is best-effort: a stale or malformed cookie
        // must not prevent the requested page from loading. Explicit backup
        // imports use the checked result directly and can still roll back.
        await restoreCookiesFromFile(force: backupRestorePending);
        return true;
      }
      if (kIsWeb) {
        await clearPersistedCookies();
        return true;
      }
      return _clearAllCookies();
    });
  }

  /// Applies the final retention preference when the browser closes.
  ///
  /// Queuing this with preference writes ensures the final selected mode is
  /// applied before cookies are persisted or cleared.
  static Future<void> handleBrowserClose({bool sensitive = false}) {
    return _serializeRetentionOperation(() async {
      if (await BrowserProfileService.hasPendingAction()) {
        // The live WebView still uses the old profile; leave the imported
        // snapshot and its one-time restore marker intact until the next launch.
        return;
      }
      if (await getRetentionMode()) {
        if (sensitive) return;
        await _persistCookiesToFile();
        await clearBackupRestorePending();
      } else if (await consumeBackupRestorePending()) {
        // Keep imported cookies for this browser lifecycle only.
      } else {
        await _clearAllCookies();
      }
    });
  }

  static Future<T> _serializeRetentionOperation<T>(
    Future<T> Function() operation,
  ) {
    final completer = Completer<T>();
    _retentionOperations.add(_QueuedRetentionOperation(operation, completer));
    if (!_isRunningRetentionOperation) {
      _isRunningRetentionOperation = true;
      _runNextRetentionOperation();
    }
    return completer.future;
  }

  /// Runs a group of cookie operations atomically relative to browser close,
  /// retention changes, and cookie persistence. The callback must use the
  /// lower-level cookie methods and must not enqueue another retention action.
  static Future<T> runExclusiveRetentionOperation<T>(
    Future<T> Function() operation,
  ) {
    return _serializeRetentionOperation(operation);
  }

  static void _runNextRetentionOperation() {
    if (_retentionOperations.isEmpty) {
      _isRunningRetentionOperation = false;
      return;
    }

    final queuedOperation = _retentionOperations.removeFirst();
    Future<dynamic>.sync(queuedOperation.run).then<void>(
      (value) {
        if (_retentionOperations.isEmpty) {
          _isRunningRetentionOperation = false;
        } else {
          _runNextRetentionOperation();
        }
        queuedOperation.completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_retentionOperations.isEmpty) {
          _isRunningRetentionOperation = false;
        } else {
          _runNextRetentionOperation();
        }
        queuedOperation.completer.completeError(error, stackTrace);
      },
    );
  }

  /// Marks an explicit backup restore so cookies can be loaded once even
  /// when the destination normally clears cookies when the browser closes.
  static Future<void> markBackupRestorePending() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_backupRestorePendingKey, true)) {
      throw StateError('无法保存内置浏览器Cookies恢复状态');
    }
  }

  static Future<bool> hasBackupRestorePending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_backupRestorePendingKey) ?? false;
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.hasBackupRestorePending error: $e');
      return false;
    }
  }

  /// Consumes the one-time restore marker when the browser page closes.
  static Future<bool> consumeBackupRestorePending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getBool(_backupRestorePendingKey) ?? false;
      if (pending) await prefs.remove(_backupRestorePendingKey);
      return pending;
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.consumeBackupRestorePending error: $e');
      return false;
    }
  }

  static Future<void> clearBackupRestorePending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_backupRestorePendingKey);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearBackupRestorePending error: $e');
    }
  }

  // ===========================================================================
  // File path for cookie persistence
  // ===========================================================================

  /// Returns the path to the cookie persistence file.
  static Future<String> get _cookiesFilePath async {
    if (_testMode) {
      // In test mode, we don't actually use file paths
      return '';
    }
    try {
      final dir = await AppStorage.directory;
      return p.join(dir, _cookiesFileName);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService._cookiesFilePath error: $e');
      // Never fall back to a relative path: file operations resolve relative
      // paths against the process CWD (e.g. "/" on Android) and would throw.
      return p.join(Directory.systemTemp.path, _cookiesFileName);
    }
  }

  // ===========================================================================
  // Cookie persistence — save/load/clear
  // ===========================================================================

  /// Persists all currently stored cookies (from the platform CookieManager)
  /// to a local JSON file. Does nothing if retention mode is disabled.
  ///
  /// Should be called periodically while browsing (e.g. after page loads)
  /// and when the browser is closing.
  ///
  /// On platforms with an authoritative [CookieManager.getAllCookies]
  /// (iOS/macOS) the file mirrors the exact snapshot — cookies deleted by
  /// sites stay deleted. The per-domain fallback replaces known root-path
  /// cookies for successfully queried hosts while preserving path-scoped
  /// cookies and cookies for failed or unvisited hosts.
  static Future<void> persistCookiesToFile() {
    return _serializeRetentionOperation(() async {
      if (await BrowserProfileService.hasPendingAction()) return;
      await _persistCookiesToFile();
    });
  }

  static Future<void> _persistCookiesToFile() async {
    final operation = OperationLog.start(
      OperationLogModule.browser,
      OperationLogAction.save,
    );
    try {
      if (!await getRetentionMode()) {
        operation.cancel();
        return;
      }
      final result = await _collectPlatformCookies();
      // If enumeration was impossible (e.g. no visited domains recorded on
      // a platform without getAllCookies), don't overwrite the existing file.
      if (result.cookies == null) {
        await _removeGoogleSessionCookiesFromFile();
        return;
      }
      final collected = _withoutGoogleSessionCookies(
        result.cookies!.map(_cookieToMap).toList(),
      );
      if (result.complete) {
        await _writeCookiesFile(collected);
      } else {
        final fileCookies = _withoutGoogleSessionCookies(
          await _readCookiesFile(),
        );
        fileCookies.removeWhere(
          (cookie) =>
              _rootPathCookieAppliesToAnyHost(cookie, result.queriedHosts),
        );
        await _writeCookiesFile(_mergeCookies(fileCookies, collected));
      }
      if (!result.complete) operation.warn(OperationLogStage.fallback);
      operation.success();
    } catch (e) {
      operation.fail(e);
    }
  }

  /// Captures cookies for an explicitly requested backup without changing the
  /// user's retention preference or persisted cookie file. On platforms
  /// without a full-store API, this includes cookies readable for URLs visited
  /// in Stroom's built-in browser during the current session, plus previously
  /// retained cookies when cookie retention is enabled.
  static Future<List<Map<String, dynamic>>?> snapshotCookiesForBackup() {
    return _serializeRetentionOperation(() async {
      final retentionEnabled = await getRetentionMode();
      try {
        try {
          await _removeGoogleSessionCookiesFromFile();
        } catch (e) {
          debugPrint(
            'BrowserCookieService.snapshotCookiesForBackup could not scrub the saved cookie snapshot: $e',
          );
        }
        final result = await _collectPlatformCookies();
        if (result.cookies == null) {
          if (!retentionEnabled) return null;
          final persistedCookies = _withoutGoogleSessionCookies(
            await _readCookiesFileForBackup(),
          );
          return persistedCookies.isEmpty ? null : persistedCookies;
        }

        final currentCookies = _withoutGoogleSessionCookies(
          result.cookies!.map(_cookieToMap).toList(),
        );
        if (result.complete) return currentCookies;
        if (!retentionEnabled) return currentCookies;

        final persistedCookies = _withoutGoogleSessionCookies(
          await _readCookiesFileForBackup(),
        );
        persistedCookies.removeWhere(
          (cookie) =>
              _rootPathCookieAppliesToAnyHost(cookie, result.queriedHosts),
        );
        return _mergeCookies(persistedCookies, currentCookies);
      } catch (e) {
        _discardUnsafeCookieDebugLog(
            'BrowserCookieService.snapshotCookiesForBackup error: $e');
        return null;
      }
    });
  }

  static Future<List<Map<String, dynamic>>> _readCookiesFileForBackup() async {
    try {
      return await _readCookiesFile();
    } catch (e) {
      debugPrint(
        'BrowserCookieService.snapshotCookiesForBackup could not read the saved cookie snapshot: $e',
      );
      return [];
    }
  }

  /// Restores cookies from the local JSON file to the platform CookieManager.
  /// Does nothing if retention mode is disabled unless [force] is true.
  /// Backup import uses [force] because restoring an explicitly selected
  /// category must not depend on the destination's local retention setting.
  ///
  /// Should be called when the WebView is created and a new page is about
  /// to load, so that previously persisted cookies are available.
  ///
  /// A malformed or invalid entry only skips that cookie — it never aborts
  /// the restoration of the remaining cookies.
  static Future<void> restoreCookiesFromFile({bool force = false}) async {
    await restoreCookiesFromFileChecked(force: force);
  }

  /// Restores the persisted cookie snapshot and reports whether every cookie
  /// was applied successfully. Backup import can opt into restoring the prior
  /// live values before returning a failure.
  static Future<bool> restoreCookiesFromFileChecked({
    bool force = false,
    bool rollbackOnFailure = false,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.browser,
      OperationLogAction.restore,
    );
    try {
      if (!force && !await getRetentionMode()) {
        operation.cancel();
        return true;
      }
      final restored = await restoreCookiesFromSnapshot(
        await _readCookiesFile(),
        force: true,
        rollbackOnFailure: rollbackOnFailure,
      );
      if (restored) {
        operation.success();
      } else {
        operation.fail(StateError('cookie restore incomplete'));
      }
      return restored;
    } catch (e) {
      operation.fail(e);
      return false;
    }
  }

  /// Restores cookies from a captured in-memory snapshot without persisting it.
  /// [rollbackOnFailure] captures the live values for the target cookies and
  /// restores them if any cookie is rejected. This is used by backup import,
  /// which must not leave a partially applied cookie snapshot.
  static Future<bool> restoreCookiesFromSnapshot(
    List<Map<String, dynamic>> cookies, {
    bool force = false,
    bool rollbackOnFailure = false,
  }) async {
    if (!force && !await getRetentionMode()) return true;
    final safeCookies = _withoutGoogleSessionCookies(cookies);
    if (rollbackOnFailure) {
      try {
        validateCookieSnapshotForRestore(safeCookies);
      } catch (e) {
        _discardUnsafeCookieDebugLog(
          'BrowserCookieService.restoreCookiesFromSnapshot invalid snapshot: $e',
        );
        return false;
      }
    }
    final rollbackState = rollbackOnFailure
        ? await _captureCookieRestoreRollbackState(safeCookies)
        : null;
    if (rollbackOnFailure && rollbackState == null) return false;

    final attemptedCookies = <_CookieRestoreRollbackEntry>[];
    var allCookiesRestored = true;
    for (var index = 0; index < safeCookies.length; index++) {
      final cookieMap = safeCookies[index];
      try {
        final name = cookieMap['name'];
        final domain = cookieMap['domain'];
        if (name is! String || name.isEmpty) {
          allCookiesRestored = false;
          continue;
        }
        if (domain is! String || domain.isEmpty) {
          allCookiesRestored = false;
          continue;
        }
        final value = cookieMap['value'];
        if (value == null) {
          allCookiesRestored = false;
          continue;
        }
        final valueStr = value.toString();
        // Semicolons in the value would corrupt the native cookie string
        // ("name=value; Path=..."); skip such cookies instead.
        if (valueStr.contains(';')) {
          allCookiesRestored = false;
          continue;
        }
        final cleanDomain =
            domain.startsWith('.') ? domain.substring(1) : domain;
        if (rollbackOnFailure) {
          attemptedCookies.add(rollbackState![index]);
        }
        final restored = await cookiePlatform.setCookie(
          url: WebUri(_cookieUrl(cleanDomain, cookieMap['path'] as String?)),
          name: name,
          value: valueStr,
          // Only genuine domain cookies (leading dot) keep the Domain
          // attribute; host-only cookies (including those stamped with the
          // visited host by the Android fallback) are restored as host-only.
          domain: domain.startsWith('.') ? domain : null,
          path: (cookieMap['path'] as String?) ?? '/',
          expiresDate: cookieMap['expiresDate'] as int?,
          isSecure: cookieMap['isSecure'] as bool?,
          isHttpOnly: cookieMap['isHttpOnly'] as bool?,
          sameSite: HTTPCookieSameSitePolicy.fromNativeValue(
            cookieMap['sameSite'],
          ),
        );
        if (!restored) {
          allCookiesRestored = false;
          if (rollbackOnFailure) {
            await _rollbackCookieRestore(attemptedCookies);
            return false;
          }
        }
      } catch (e) {
        allCookiesRestored = false;
        _discardUnsafeCookieDebugLog(
          'BrowserCookieService.restoreCookiesFromSnapshot: skipping cookie: $e',
        );
        if (rollbackOnFailure) {
          await _rollbackCookieRestore(attemptedCookies);
          return false;
        }
      }
    }
    return allCookiesRestored;
  }

  static Future<List<_CookieRestoreRollbackEntry>?>
      _captureCookieRestoreRollbackState(
    List<Map<String, dynamic>> cookies,
  ) async {
    final snapshots = <_CookieRestoreRollbackEntry>[];
    try {
      for (final cookie in cookies) {
        final domain = cookie['domain'] as String;
        final path = cookie['path'] as String? ?? '/';
        final cleanDomain =
            domain.startsWith('.') ? domain.substring(1) : domain;
        final url = WebUri(_cookieUrl(cleanDomain, path));
        final liveCookies = await cookiePlatform.getCookies(url: url);
        Map<String, dynamic>? previousCookie;
        for (final liveCookie in liveCookies) {
          final liveMap = _cookieToMap(liveCookie);
          if (liveMap['name'] == cookie['name'] &&
              (liveMap['path'] as String? ?? '/') == path &&
              _rollbackCookieDomain(liveMap['domain'], cleanDomain) ==
                  _rollbackCookieDomain(cookie['domain'], cleanDomain)) {
            previousCookie = liveMap;
            break;
          }
        }
        snapshots.add(
          _CookieRestoreRollbackEntry(
            targetCookie: cookie,
            previousCookie: previousCookie,
          ),
        );
      }
      return snapshots;
    } catch (e) {
      _discardUnsafeCookieDebugLog(
        'BrowserCookieService._captureCookieRestoreRollbackState error: $e',
      );
      return null;
    }
  }

  static Future<void> _rollbackCookieRestore(
    List<_CookieRestoreRollbackEntry> snapshots,
  ) async {
    for (final snapshot in snapshots.reversed) {
      final target = snapshot.targetCookie;
      final targetDomain = target['domain'] as String;
      final cleanDomain = targetDomain.startsWith('.')
          ? targetDomain.substring(1)
          : targetDomain;
      final targetPath = target['path'] as String? ?? '/';
      final url = WebUri(_cookieUrl(cleanDomain, targetPath));
      try {
        final previous = snapshot.previousCookie;
        final restored = previous == null
            ? await cookiePlatform.deleteCookie(
                url: url,
                name: target['name'] as String,
                path: targetPath,
                domain: targetDomain.startsWith('.') ? targetDomain : null,
              )
            : await cookiePlatform.setCookie(
                url: url,
                name: previous['name'] as String,
                value: previous['value'].toString(),
                domain: (previous['domain'] as String?)?.startsWith('.') == true
                    ? previous['domain'] as String
                    : null,
                path: previous['path'] as String? ?? '/',
                expiresDate: previous['expiresDate'] as int?,
                isSecure: previous['isSecure'] as bool?,
                isHttpOnly: previous['isHttpOnly'] as bool?,
                sameSite: HTTPCookieSameSitePolicy.fromNativeValue(
                  previous['sameSite'],
                ),
              );
        if (!restored) {
          _discardUnsafeCookieDebugLog(
            'BrowserCookieService._rollbackCookieRestore could not restore '
            'cookie ${target['name']}',
          );
        }
      } catch (e) {
        _discardUnsafeCookieDebugLog(
          'BrowserCookieService._rollbackCookieRestore error: $e',
        );
      }
    }
  }

  static String _rollbackCookieDomain(Object? domain, String host) =>
      (domain is String ? domain : host).toLowerCase();

  static String _cookieUrl(String host, String? path) =>
      Uri(scheme: 'https', host: host, path: path ?? '/').toString();

  /// Validates the shape of a cookie snapshot before a backup import mutates
  /// the current cookie store. Runtime cookie-store failures are still handled
  /// by [restoreCookiesFromSnapshot] after this structural check.
  static void validateCookieSnapshotForRestore(Object? snapshot) {
    if (snapshot is! List) {
      throw const FormatException('结构不是Cookies对象数组');
    }
    for (final item in snapshot) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('包含非对象Cookie记录');
      }
      final name = item['name'];
      final domain = item['domain'];
      final value = item['value'];
      if (name is! String || name.isEmpty) {
        throw const FormatException('Cookie名称无效');
      }
      if (domain is! String || domain.isEmpty) {
        throw const FormatException('Cookie域名无效');
      }
      if (value is! String || value.contains(';')) {
        throw const FormatException('Cookie值无效');
      }
      if (item['path'] != null && item['path'] is! String) {
        throw const FormatException('Cookie路径类型无效');
      }
      if (item['expiresDate'] != null && item['expiresDate'] is! int) {
        throw const FormatException('Cookie过期时间类型无效');
      }
      if (item['isSecure'] != null && item['isSecure'] is! bool) {
        throw const FormatException('Cookie安全标记类型无效');
      }
      if (item['isHttpOnly'] != null && item['isHttpOnly'] is! bool) {
        throw const FormatException('Cookie HttpOnly标记类型无效');
      }
      final sameSite = item['sameSite'];
      if (sameSite != null && sameSite is! String && sameSite is! int) {
        throw const FormatException('Cookie SameSite类型无效');
      }
      // Exercise the plugin's value conversion during preflight, before any
      // existing cookies or other selected categories can be cleared.
      HTTPCookieSameSitePolicy.fromNativeValue(sameSite);
    }
  }

  /// Returns persisted cookies grouped by domain.
  ///
  /// Reads from the local JSON file (or test in-memory store).
  /// Returns empty map if the file doesn't exist or is empty.
  static Future<Map<String, List<Map<String, dynamic>>>>
      getCookiesFromFile() async {
    final operation = OperationLog.start(
      OperationLogModule.browser,
      OperationLogAction.load,
    );
    try {
      final list = await _readCookiesFile();
      operation.success();
      return _groupAndSort(list);
    } catch (e) {
      operation.fail(e);
      return {};
    }
  }

  /// Reads the persisted snapshot without hiding storage or format failures.
  /// Backup import must not treat an unreadable destination snapshot as empty,
  /// because that could discard destination-only cookies from the merged file.
  static Future<Map<String, List<Map<String, dynamic>>>>
      getCookiesFromFileChecked() async {
    final list = await _readCookiesFile(throwOnInvalidStructure: true);
    validateCookieSnapshotForRestore(list);
    return _groupAndSort(list);
  }

  /// Returns cookies grouped by domain, combining data from the persisted
  /// file store and the platform CookieManager.
  ///
  /// This is the main method to use for the cookies management page.
  /// When the platform snapshot is authoritative (iOS/macOS) it is shown
  /// as-is; on platforms without [CookieManager.getAllCookies] the partial
  /// per-domain snapshot is merged with the file (platform wins per
  /// domain/name/path; file entries for domains not visited this session
  /// are still shown).
  static Future<Map<String, List<Map<String, dynamic>>>>
      getCookiesGrouped() async {
    final operation = OperationLog.start(
      OperationLogModule.browser,
      OperationLogAction.load,
    );
    final platformCookies = <Map<String, dynamic>>[];
    var platformComplete = false;
    var platformReadSucceeded = false;
    try {
      final all = await cookiePlatform.getAllCookies();
      platformCookies.addAll(all.map(_cookieToMap));
      platformComplete = true;
      platformReadSucceeded = true;
    } on UnimplementedError {
      // Android/Windows: no getAllCookies — enumerate per visited domain.
      try {
        final successfulHosts = await _collectPerDomainCookies(platformCookies);
        platformReadSucceeded = successfulHosts.isNotEmpty;
        operation.warn(OperationLogStage.fallback);
      } catch (error) {
        operation.fail(error);
      }
    } catch (e) {
      operation.warn(OperationLogStage.fallback, error: e);
    }

    List<Map<String, dynamic>> fileCookies;
    var fileReadSucceeded = false;
    try {
      fileCookies = await _readCookiesFile();
      fileReadSucceeded = true;
    } catch (e) {
      operation.warn(OperationLogStage.fallback, error: e);
      fileCookies = [];
    }

    if (platformComplete) {
      // Authoritative snapshot — show it as-is (even when empty, so cookies
      // deleted on the platform do not resurface from the file). Google
      // session cookies stay in the platform WebView store and are hidden
      // from the browser data settings page.
      return _groupAndSort(_withoutGoogleSessionCookies(platformCookies));
    }
    if (!platformReadSucceeded && !fileReadSucceeded) {
      operation.fail(StateError('cookie sources unavailable'));
      return {};
    }
    // Partial or failed platform data: merge file + platform (platform wins
    // on conflicts).
    return _groupAndSort(
      _mergeCookies(
        _withoutGoogleSessionCookies(fileCookies),
        _withoutGoogleSessionCookies(platformCookies),
      ),
    );
  }

  /// Enumerates cookies for every visited host and visited URL path (in
  /// parallel) and appends them to [out]. HTTPS queries expose both secure
  /// and non-secure cookies. Host-only cookies (whose platform `domain` is
  /// null) are stamped with the visited host so they group, match and restore
  /// correctly. Duplicate cookies returned for multiple paths are collapsed.
  /// Returns hosts with at least one successful query, including hosts whose
  /// successful queries returned no cookies.
  static Future<Set<String>> _collectPerDomainCookies(
    List<Map<String, dynamic>> out,
  ) async {
    final successfulHosts = <String>{};
    await Future.wait(
      _visitedDomains.map((host) async {
        final queryUrls = <String>{'https://$host'};
        for (final visitedUrl in _visitedUrls) {
          final uri = Uri.tryParse(visitedUrl);
          if (uri == null || uri.host != host) continue;

          // The cookie API filters by URL path. Keep the visited path while
          // using HTTPS so both secure and non-secure cookies are returned.
          final httpsUri = uri.replace(scheme: 'https');
          queryUrls.add(
            httpsUri.path == '/'
                ? httpsUri.replace(path: '').toString()
                : httpsUri.toString(),
          );
        }

        var querySucceeded = false;
        final hostCookies = <Map<String, dynamic>>[];
        await Future.wait(
          queryUrls.map((url) async {
            try {
              final cookies = await cookiePlatform.getCookies(url: WebUri(url));
              querySucceeded = true;
              for (final cookie in cookies) {
                final map = _cookieToMap(cookie);
                if (map['domain'] == null) map['domain'] = host;
                hostCookies.add(map);
              }
            } catch (e) {
              _discardUnsafeCookieDebugLog(
                'BrowserCookieService._collectPerDomainCookies: $url error: $e',
              );
            }
          }),
        );

        if (querySucceeded) {
          out.addAll(_mergeCookies(<Map<String, dynamic>>[], hostCookies));
          successfulHosts.add(host);
        }
      }),
    );
    return successfulHosts;
  }

  /// Clears all persisted cookies from the local JSON file.
  static Future<void> clearPersistedCookies() async {
    try {
      await _writeCookiesFile([]);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearPersistedCookies error: $e');
    }
  }

  // ===========================================================================
  // Cookie management via CookieManager
  // ===========================================================================

  /// Clears all cookies from both the platform CookieManager and the
  /// persisted local file.
  static Future<bool> clearAllCookies() {
    return _serializeRetentionOperation(_clearAllCookies);
  }

  static Future<bool> _clearAllCookies() async {
    try {
      await clearBackupRestorePending();
      await clearPersistedCookies();
      return await clearPlatformCookies();
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearAllCookies error: $e');
      return false;
    }
  }

  /// Clears the live platform cookie store without changing the persisted
  /// snapshot. Backup restore uses this before replacing that snapshot.
  static Future<bool> clearPlatformCookies() async {
    try {
      // If the platform reports a failed clear, do not allow a new page to
      // load with stale cookies or continue a backup restore transaction.
      final cleared = await cookiePlatform.deleteAllCookies();
      if (!cleared) return false;
      await clearBackupRestorePending();
      return true;
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearPlatformCookies error: $e');
      return false;
    }
  }

  /// Clears all cookies for the specified [domain] from the platform
  /// CookieManager and the persisted file.
  ///
  /// [domain] should be a domain name like "example.com".
  /// Leading dots (e.g. ".example.com") are automatically stripped.
  /// Cookies at known paths are expired separately because the native API
  /// only expires cookies at the given path.
  /// Returns false when the platform cannot provide a complete cookie
  /// snapshot, since URL-filtered queries cannot prove every path was cleared.
  static Future<bool> clearCookiesForDomain(String domain) {
    return _serializeRetentionOperation(() => _clearCookiesForDomain(domain));
  }

  static Future<bool> _clearCookiesForDomain(String domain) async {
    try {
      final cleanDomain = domain.startsWith('.') ? domain.substring(1) : domain;
      if (cleanDomain.isEmpty) return false;

      // The native delete API operates on one path at a time. Preserve the
      // paths from the saved snapshot before removing that domain, and add
      // paths from a complete platform snapshot where the platform supports
      // getAllCookies (iOS/macOS).
      final paths = <String>{'/'};
      var completePlatformSnapshot = false;

      try {
        _addCookiePathsForDomain(await _readCookiesFile(), cleanDomain, paths);
      } catch (e) {
        _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearCookiesForDomain path read error: $e',
        );
      }
      try {
        final allCookies = await cookiePlatform.getAllCookies();
        completePlatformSnapshot = true;
        _addCookiePathsForDomain(
          allCookies.map(_cookieToMap),
          cleanDomain,
          paths,
        );
      } on UnimplementedError {
        // Android/Windows do not expose a complete cookie snapshot.
        await _addPathsFromVisitedUrls(cleanDomain, paths);
      } catch (e) {
        _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearCookiesForDomain platform read error: $e',
        );
        await _addPathsFromVisitedUrls(cleanDomain, paths);
      }

      // Also remove from persisted store after collecting the paths it knows.
      await _removeDomainFromFile(domain);

      // Expire both host-only and domain cookies (leading-dot domain) at
      // every known path, over both schemes.
      final deleteCalls = <Future<bool>>[];
      for (final path in paths) {
        // The native implementation enumerates cookies applicable to the URL
        // before expiring them, so the URL itself must match the cookie path.
        final urlPath =
            path == '/' ? '' : (path.startsWith('/') ? path : '/$path');
        final httpsUrl = WebUri('https://$cleanDomain$urlPath');
        final httpUrl = WebUri('http://$cleanDomain$urlPath');
        deleteCalls.addAll([
          cookiePlatform.deleteCookies(url: httpsUrl, path: path),
          cookiePlatform.deleteCookies(
            url: httpsUrl,
            path: path,
            domain: '.$cleanDomain',
          ),
          cookiePlatform.deleteCookies(url: httpUrl, path: path),
          cookiePlatform.deleteCookies(
            url: httpUrl,
            path: path,
            domain: '.$cleanDomain',
          ),
        ]);
      }
      final results = await Future.wait(deleteCalls);

      return completePlatformSnapshot && results.every((r) => r);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService.clearCookiesForDomain error: $e');
      return false;
    }
  }

  /// Deletes a specific cookie by domain and name from both the platform
  /// CookieManager and the persisted file.
  ///
  /// [domain] should be a domain name like "example.com" (leading dots are
  /// stripped for the URL; the raw [domain] is forwarded to the platform so
  /// the exact stored cookie is expired — genuine domain cookies keep their
  /// leading dot, host-only cookies are expired without a Domain attribute).
  static Future<bool> deleteCookie(
    String domain,
    String name, {
    String? path,
  }) {
    if (name.isEmpty) return Future.value(false);
    return _serializeRetentionOperation(() async {
      try {
        // Remove the persisted entry and native cookie in the same serialized
        // operation so a concurrent snapshot cannot restore the deletion.
        await _removeCookieFromFile(domain, name, path: path);

        final cleanDomain =
            domain.startsWith('.') ? domain.substring(1) : domain;
        if (cleanDomain.isEmpty) return false;

        final httpsUrl = WebUri('https://$cleanDomain');
        final httpUrl = WebUri('http://$cleanDomain');

        final results = await Future.wait([
          cookiePlatform.deleteCookie(
            url: httpsUrl,
            name: name,
            path: path ?? '/',
            domain: domain.startsWith('.') ? domain : null,
          ),
          cookiePlatform.deleteCookie(
            url: httpUrl,
            name: name,
            path: path ?? '/',
            domain: domain.startsWith('.') ? domain : null,
          ),
        ]);

        return results.every((r) => r);
      } catch (e) {
        _discardUnsafeCookieDebugLog(
            'BrowserCookieService.deleteCookie error: $e');
        return false;
      }
    });
  }

  // ===========================================================================
  // Internal helpers
  // ===========================================================================

  /// Collects the platform cookie store, using per-domain enumeration as a
  /// fallback on platforms without [CookieManager.getAllCookies].
  ///
  /// Returns `(cookies: null, complete: false)` when enumeration was
  /// impossible (nothing known to query or every query failed), so callers can
  /// avoid clobbering the persisted store. Successful queries are recorded in
  /// `queriedHosts`, including hosts that returned no cookies.
  ///
  /// `complete` is true when [CookiePlatform.getAllCookies] succeeded — the
  /// snapshot then covers the whole platform store and must be used WITHOUT
  /// merging with the file (a cookie the site deleted would resurrect).
  /// When `complete` is false the snapshot is partial and callers merge it
  /// with the persisted file. Successful per-domain queries are listed so
  /// root-path entries can be replaced only for those hosts.
  static Future<
          ({List<Cookie>? cookies, bool complete, Set<String> queriedHosts})>
      _collectPlatformCookies() async {
    try {
      final all = await cookiePlatform.getAllCookies();
      return (cookies: all, complete: true, queriedHosts: <String>{});
    } on UnimplementedError {
      final collected = <Map<String, dynamic>>[];
      final queriedHosts = await _collectPerDomainCookies(collected);
      if (queriedHosts.isEmpty) {
        // No visited domains or every per-domain query failed — do not
        // clobber the persisted store with an unavailable snapshot.
        return (cookies: null, complete: false, queriedHosts: queriedHosts);
      }
      final cookies = collected
          .map(
            (m) => Cookie(
              name: m['name'] as String? ?? '',
              value: m['value'] as String? ?? '',
              domain: m['domain'] as String?,
              path: m['path'] as String?,
              expiresDate: m['expiresDate'] as int?,
              isSecure: m['isSecure'] as bool?,
              isHttpOnly: m['isHttpOnly'] as bool?,
              sameSite: HTTPCookieSameSitePolicy.fromNativeValue(m['sameSite']),
            ),
          )
          .toList();
      return (cookies: cookies, complete: false, queriedHosts: queriedHosts);
    }
  }

  /// Whether a persisted root-path cookie applies to any successfully queried
  /// host. Per-domain enumeration queries each host at `/`, so path-scoped
  /// cookies cannot be proven stale by an empty result.
  static bool _rootPathCookieAppliesToAnyHost(
    Map<String, dynamic> cookie,
    Set<String> hosts,
  ) {
    final path = cookie['path'];
    if (path != null && path != '/') return false;
    final cookieDomain = cookie['domain'];
    if (cookieDomain is! String || cookieDomain.isEmpty) return false;
    final isDomainCookie = cookieDomain.startsWith('.');
    final domain = (isDomainCookie ? cookieDomain.substring(1) : cookieDomain)
        .toLowerCase();
    if (domain.isEmpty) return false;
    return hosts.any((host) {
      final normalizedHost = host.toLowerCase();
      return normalizedHost == domain ||
          (isDomainCookie && normalizedHost.endsWith('.$domain'));
    });
  }

  /// Adds the paths belonging to [domain] from a set of cookie records.
  /// [hostForNullDomain] is used for host-only cookies returned by a URL query.
  static void _addCookiePathsForDomain(
    Iterable<Map<String, dynamic>> cookies,
    String domain,
    Set<String> paths, {
    String? hostForNullDomain,
  }) {
    for (final cookie in cookies) {
      final cookieDomain = cookie['domain'] ?? hostForNullDomain;
      if (cookieDomain is! String) continue;
      final cleanCookieDomain = cookieDomain.startsWith('.')
          ? cookieDomain.substring(1)
          : cookieDomain;
      if (cleanCookieDomain.toLowerCase() != domain.toLowerCase()) continue;
      final path = cookie['path'];
      if (path is String && path.isNotEmpty) paths.add(path);
    }
  }

  /// Queries each recent visited URL in [domain]'s host tree and adds the
  /// paths of matching live cookies. This provides path discovery on
  /// Android/Windows, where [CookiePlatform.getAllCookies] is unavailable and
  /// retention may be disabled so the file has no path records.
  static Future<void> _addPathsFromVisitedUrls(
    String domain,
    Set<String> paths,
  ) async {
    final normalizedDomain = domain.toLowerCase();
    final urls = _visitedUrls.where((url) {
      final host = Uri.tryParse(url)?.host.toLowerCase();
      return host != null &&
          (host == normalizedDomain || host.endsWith('.$normalizedDomain'));
    });

    await Future.wait(
      urls.map((url) async {
        final uri = Uri.parse(url);
        try {
          // HTTPS exposes both secure and non-secure cookies for this URL path.
          final cookies = await cookiePlatform.getCookies(
            url: WebUri(uri.replace(scheme: 'https').toString()),
          );
          _addCookiePathsForDomain(
            cookies.map(_cookieToMap),
            domain,
            paths,
            hostForNullDomain: uri.host,
          );
        } catch (e) {
          _discardUnsafeCookieDebugLog(
            'BrowserCookieService._addPathsFromVisitedUrls: $url error: $e',
          );
        }
      }),
    );
  }

  /// Converts a [Cookie] object to a serializable map.
  static Map<String, dynamic> _cookieToMap(Cookie cookie) {
    return cookie.toJson();
  }

  static const _googleSessionCookieDomains = <String>[
    'google.com',
    'googleapis.com',
    'googleusercontent.com',
  ];

  /// Google sign-in cookies remain in the platform WebView store and must
  /// never enter Stroom's cookie snapshot files or backups. LLM connectors use
  /// stored API credentials independently of browser cookies.
  static bool _isGoogleSessionCookie(Map<String, dynamic> cookie) {
    final rawDomain = cookie['domain'];
    if (rawDomain is! String) return false;
    final domain =
        rawDomain.toLowerCase().trim().replaceFirst(RegExp(r'^\.'), '');
    if (domain.isEmpty) return false;
    if (_googleSessionCookieDomains.any(
      (suffix) => domain == suffix || domain.endsWith('.$suffix'),
    )) {
      return true;
    }
    return RegExp(r'(^|\.)google\.[a-z]{2,3}(\.[a-z]{2})?$').hasMatch(domain);
  }

  static List<Map<String, dynamic>> _withoutGoogleSessionCookies(
    List<Map<String, dynamic>> cookies,
  ) =>
      cookies.where((cookie) => !_isGoogleSessionCookie(cookie)).toList();

  /// Scrubs pre-existing Google session cookies when the browser starts and
  /// before any snapshot or backup is written.
  static Future<void> _removeGoogleSessionCookiesFromFile() async {
    final cookies = await _readCookiesFile();
    final safeCookies = _withoutGoogleSessionCookies(cookies);
    if (safeCookies.length != cookies.length) {
      await _writeCookiesFile(safeCookies);
    }
  }

  /// Groups a flat cookie list by domain (alphabetically sorted).
  static Map<String, List<Map<String, dynamic>>> _groupAndSort(
    List<Map<String, dynamic>> cookies,
  ) {
    final map = <String, List<Map<String, dynamic>>>{};
    for (final cookie in cookies) {
      final domain = cookie['domain'] as String? ?? 'unknown';
      map.putIfAbsent(domain, () => []).add(cookie);
    }
    final sortedKeys = map.keys.toList()..sort();
    final sortedMap = <String, List<Map<String, dynamic>>>{};
    for (final key in sortedKeys) {
      sortedMap[key] = map[key]!;
    }
    return sortedMap;
  }

  /// Merges [override] entries on top of [base] entries. Two cookies are
  /// considered the same when their domain, name and path are equal.
  /// Platform (override) data wins so freshly-read cookies replace
  /// stale file entries.
  static List<Map<String, dynamic>> _mergeCookies(
    List<Map<String, dynamic>> base,
    List<Map<String, dynamic>> override,
  ) {
    String keyOf(Map<String, dynamic> cookie) {
      final domain = cookie['domain'];
      final name = cookie['name'];
      final path = cookie['path'] as String? ?? '/';
      return '$domain\u0000$name\u0000$path';
    }

    final byKey = <String, Map<String, dynamic>>{};
    for (final cookie in base) {
      byKey[keyOf(cookie)] = cookie;
    }
    for (final cookie in override) {
      byKey[keyOf(cookie)] = cookie;
    }
    return byKey.values.toList();
  }

  /// Merges an imported snapshot into the local cookie list. Imported cookies
  /// replace matching domain/name/path entries; other local cookies remain.
  static List<Map<String, dynamic>> mergeCookieSnapshots(
    List<Map<String, dynamic>> existing,
    List<Map<String, dynamic>> imported,
  ) =>
      _mergeCookies(
        _withoutGoogleSessionCookies(existing),
        _withoutGoogleSessionCookies(imported),
      );

  /// Writes cookies atomically (temp file + rename) so a crash mid-write
  /// cannot corrupt the persisted store. The temp file gets a unique suffix
  /// so concurrent writers (page-load persist + dispose persist) cannot
  /// interleave inside the same tmp file.
  static Future<void> _writeCookiesFile(
    List<Map<String, dynamic>> cookies,
  ) async {
    if (_testMode) {
      _testCookies = cookies;
      return;
    }
    if (WebFileStore.isTestMode) {
      await WebFileStore.write(
        _cookiesWebFileKey,
        Uint8List.fromList(utf8.encode(jsonEncode(cookies))),
      );
      return;
    }
    final path = await _cookiesFilePath;
    final tmpPath = '$path.tmp-${DateTime.now().microsecondsSinceEpoch}';
    await File(tmpPath).writeAsString(jsonEncode(cookies));
    await File(tmpPath).rename(path);
  }

  /// Reads cookies list from the persistence file (or in-memory store in
  /// test mode).
  static Future<List<Map<String, dynamic>>> _readCookiesFile({
    bool throwOnInvalidStructure = false,
  }) async {
    if (_testMode) {
      return _testCookies ?? [];
    }
    late final String content;
    if (WebFileStore.isTestMode) {
      final bytes = await WebFileStore.read(_cookiesWebFileKey);
      if (bytes == null) return [];
      content = utf8.decode(bytes);
    } else {
      final path = await _cookiesFilePath;
      final file = File(path);
      if (!await file.exists()) return [];
      content = await file.readAsString();
    }
    if (content.trim().isEmpty) {
      if (throwOnInvalidStructure) {
        throw const FormatException('Cookie snapshot is empty');
      }
      return [];
    }
    final decoded = jsonDecode(content);
    if (decoded is! List) {
      if (throwOnInvalidStructure) {
        throw const FormatException('Cookie snapshot must be a JSON array');
      }
      return [];
    }
    if (throwOnInvalidStructure && decoded.any((item) => item is! Map)) {
      throw const FormatException('Cookie snapshot must contain only objects');
    }
    // Validate entries eagerly: a single non-map element must not abort
    // processing of the rest (see restoreCookiesFromFile).
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  /// Removes all cookies for a given domain from the persisted file.
  static Future<void> _removeDomainFromFile(String domain) async {
    try {
      final list = await _readCookiesFile();
      final cleanDomain = domain.startsWith('.') ? domain.substring(1) : domain;
      list.removeWhere((c) {
        final d = (c['domain'] as String?) ?? '';
        final cleanD = d.startsWith('.') ? d.substring(1) : d;
        return cleanD == cleanDomain;
      });
      await _writeCookiesFile(list);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService._removeDomainFromFile error: $e');
    }
  }

  /// Removes a specific cookie by domain and name from the persisted file.
  /// When [path] is provided, only entries with that exact path are removed,
  /// keeping the file in sync with the platform deletion.
  static Future<void> _removeCookieFromFile(
    String domain,
    String name, {
    String? path,
  }) async {
    try {
      final list = await _readCookiesFile();
      final cleanDomain = domain.startsWith('.') ? domain.substring(1) : domain;
      list.removeWhere((c) {
        final d = (c['domain'] as String?) ?? '';
        final cleanD = d.startsWith('.') ? d.substring(1) : d;
        final nameMatch = (c['name'] as String?) == name;
        final pathMatch = path == null || (c['path'] as String?) == path;
        return cleanD == cleanDomain && nameMatch && pathMatch;
      });
      await _writeCookiesFile(list);
    } catch (e) {
      _discardUnsafeCookieDebugLog(
          'BrowserCookieService._removeCookieFromFile error: $e');
    }
  }

  // ===========================================================================
  // Test helper
  // ===========================================================================

  /// Directly persists a raw cookie list for testing purposes.
  /// Only available when test mode is enabled.
  @visibleForTesting
  static Future<void> persistCookiesRawForTest(
    List<Map<String, dynamic>> cookies,
  ) async {
    assert(
      _testMode,
      'persistCookiesRawForTest should only be called in test mode',
    );
    _testCookies = List.from(cookies);
  }
}

class _CookieRestoreRollbackEntry {
  const _CookieRestoreRollbackEntry({
    required this.targetCookie,
    required this.previousCookie,
  });

  final Map<String, dynamic> targetCookie;
  final Map<String, dynamic>? previousCookie;
}

class _QueuedRetentionOperation<T> {
  const _QueuedRetentionOperation(this.run, this.completer);

  final Future<T> Function() run;
  final Completer<T> completer;
}

// ===========================================================================
// Platform cookie facade
// ===========================================================================

/// Thin facade over the platform cookie operations used by
/// [BrowserCookieService]. The production implementation delegates to
/// [CookieManager]; tests install fakes to exercise the platform branches
/// (per-domain fallback, merged grouping, restore validation) without a
/// device.
@visibleForTesting
abstract class CookiePlatform {
  /// All cookies from the platform store. Throws [UnimplementedError] on
  /// platforms that cannot enumerate cookies (Android/Windows).
  Future<List<Cookie>> getAllCookies();

  /// Cookies applicable to [url].
  Future<List<Cookie>> getCookies({required WebUri url});

  /// Sets a cookie.
  Future<bool> setCookie({
    required WebUri url,
    required String name,
    required String value,
    String path = '/',
    String? domain,
    int? expiresDate,
    bool? isSecure,
    bool? isHttpOnly,
    HTTPCookieSameSitePolicy? sameSite,
  });

  /// Deletes one cookie by name (optionally constrained by path/domain).
  Future<bool> deleteCookie({
    required WebUri url,
    required String name,
    String path = '/',
    String? domain,
  });

  /// Deletes all cookies for the URL (optionally constrained by domain).
  Future<bool> deleteCookies({
    required WebUri url,
    String path,
    String? domain,
  });

  /// Deletes every cookie in the platform store.
  Future<bool> deleteAllCookies();
}

/// Production facade backed by the real [CookieManager].
/// The manager is resolved lazily so constructing this facade never touches
/// the platform (important in unit tests, where the platform is absent).
class _RealCookiePlatform implements CookiePlatform {
  CookieManager get _manager => CookieManager.instance();

  @override
  Future<List<Cookie>> getAllCookies() => _manager.getAllCookies();

  @override
  Future<List<Cookie>> getCookies({required WebUri url}) =>
      _manager.getCookies(url: url);

  @override
  Future<bool> setCookie({
    required WebUri url,
    required String name,
    required String value,
    String path = '/',
    String? domain,
    int? expiresDate,
    bool? isSecure,
    bool? isHttpOnly,
    HTTPCookieSameSitePolicy? sameSite,
  }) =>
      _manager.setCookie(
        url: url,
        name: name,
        value: value,
        path: path,
        domain: domain,
        expiresDate: expiresDate,
        isSecure: isSecure,
        isHttpOnly: isHttpOnly,
        sameSite: sameSite,
      );

  @override
  Future<bool> deleteCookie({
    required WebUri url,
    required String name,
    String path = '/',
    String? domain,
  }) =>
      _manager.deleteCookie(url: url, name: name, path: path, domain: domain);

  @override
  Future<bool> deleteCookies({
    required WebUri url,
    String path = '/',
    String? domain,
  }) =>
      _manager.deleteCookies(url: url, path: path, domain: domain);

  @override
  Future<bool> deleteAllCookies() => _manager.deleteAllCookies();
}

/// Default test-mode facade: behaves like Android (no [getAllCookies],
/// per-domain enumeration returns nothing) while accepting every mutation.
/// Mirrors the real platform's [UnimplementedError] so the fallback paths
/// are exercised, but never touches the platform channel.
class _AndroidLikeCookiePlatform implements CookiePlatform {
  @override
  Future<List<Cookie>> getAllCookies() => throw UnimplementedError(
        'getAllCookies is not implemented on the current platform',
      );

  @override
  Future<List<Cookie>> getCookies({required WebUri url}) async => [];

  @override
  Future<bool> setCookie({
    required WebUri url,
    required String name,
    required String value,
    String path = '/',
    String? domain,
    int? expiresDate,
    bool? isSecure,
    bool? isHttpOnly,
    HTTPCookieSameSitePolicy? sameSite,
  }) async =>
      true;

  @override
  Future<bool> deleteCookie({
    required WebUri url,
    required String name,
    String path = '/',
    String? domain,
  }) async =>
      true;

  @override
  Future<bool> deleteCookies({
    required WebUri url,
    String path = '/',
    String? domain,
  }) async =>
      true;

  @override
  Future<bool> deleteAllCookies() async => true;
}

void _discardUnsafeCookieDebugLog(String _) {}
