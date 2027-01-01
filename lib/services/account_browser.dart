import 'package:flutter/foundation.dart';

/// BrowserPage needs a native InAppWebView implementation. Linux has no
/// registered plugin here. Web uses an iframe whose cross-origin redirects
/// and cookies are inaccessible to Stroom, even on a desktop user agent.
bool hasAccountWebView(TargetPlatform platform, {bool web = kIsWeb}) =>
    !web &&
    const {
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }.contains(platform);

enum AccountBrowser { embedded, tab, system, systemOnly }

/// A system-managed tab is an external user agent, unlike a WebView.
/// A null result means this callback cannot run on the current platform.
Future<AccountBrowser?> chooseAccountBrowser({
  required TargetPlatform platform,
  required bool embedded,
  required bool embeddedOnly,
  required Future<bool> Function() supportsTab,
  required Future<bool?> Function() chooseInApp,
  Future<String?> Function()? windowsVersion,
  Future<bool?> Function()? linuxSiteWindow,
  bool web = kIsWeb,
}) async {
  var available = hasAccountWebView(platform, web: web);
  if (available &&
      platform == TargetPlatform.windows &&
      (embedded || embeddedOnly) &&
      windowsVersion != null) {
    try {
      final version =
          await windowsVersion().timeout(const Duration(seconds: 3));
      available = version != null && version.trim().isNotEmpty;
    } catch (_) {
      available = false;
    }
  }
  if (!web &&
      platform == TargetPlatform.linux &&
      embedded &&
      !embeddedOnly &&
      linuxSiteWindow != null) {
    try {
      available =
          await linuxSiteWindow().timeout(const Duration(seconds: 3)) == true;
    } catch (_) {
      available = false;
    }
  }
  // A callback intercepted inside BrowserPage cannot return via an OS tab.
  if (embeddedOnly) return available ? AccountBrowser.embedded : null;
  final useView = embedded && available;
  if (!useView) {
    // Web popups may require a user gesture and cannot host a native tab.
    if (web ||
        (platform != TargetPlatform.android &&
            platform != TargetPlatform.iOS)) {
      return AccountBrowser.systemOnly;
    }
    try {
      if (!await supportsTab()) return AccountBrowser.systemOnly;
    } catch (_) {
      return AccountBrowser.systemOnly;
    }
  }
  final choice = await chooseInApp();
  if (choice == null) return null;
  if (!choice) return AccountBrowser.system;
  return useView ? AccountBrowser.embedded : AccountBrowser.tab;
}
