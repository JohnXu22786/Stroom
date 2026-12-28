import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/account_browser.dart';

void main() {
  Future<AccountBrowser?> resolve(
    TargetPlatform platform, {
    bool web = false,
    bool embedded = false,
    bool only = false,
    bool? tab,
    bool? choice,
    bool ask = false,
    Future<String?> Function()? version,
    Future<bool?> Function()? linux,
  }) async {
    var prompts = 0;
    final browser = await chooseAccountBrowser(
      platform: platform,
      web: web,
      embedded: embedded,
      embeddedOnly: only,
      windowsVersion: version,
      linuxSiteWindow: linux,
      supportsTab: () async {
        if (tab == null) throw UnsupportedError('no tab');
        return tab;
      },
      chooseInApp: () async {
        prompts++;
        return choice;
      },
    );
    expect(prompts, ask ? 1 : 0);
    return browser;
  }

  test('Windows checks the runtime before offering embedded login', () async {
    const windows = TargetPlatform.windows;
    for (final probe in <Future<String?> Function()>[
      () async => null,
      () async => ' ',
      () async => throw UnsupportedError('WebView2'),
    ]) {
      expect(await resolve(windows, embedded: true, version: probe), AccountBrowser.systemOnly);
      expect(await resolve(windows, only: true, version: probe), isNull);
    }
    expect(await resolve(windows, embedded: true, version: () async => '130.0',
        ask: true, choice: true), AccountBrowser.embedded);
  });

  for (final platform in TargetPlatform.values) {
    test('Web on $platform never offers a native view', () async {
      expect(
        await resolve(platform, web: true, embedded: true),
        AccountBrowser.systemOnly,
      );
      expect(await resolve(platform, web: true, only: true), isNull);
    });
  }
  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.macOS,
  ]) {
    test(
      '$platform embedded-only skips picker and dual route honors cancel',
      () async {
        expect(await resolve(platform, only: true), AccountBrowser.embedded);
        expect(await resolve(platform, embedded: true, ask: true), isNull);
        expect(
          await resolve(platform, embedded: true, ask: true, choice: false),
          AccountBrowser.system,
        );
        expect(
          await resolve(platform, embedded: true, ask: true, choice: true),
          AccountBrowser.embedded,
        );
      },
    );
  }
  test('Linux offers WebKit only for supported website sign-in', () async {
    const platform = TargetPlatform.linux;
    expect(await resolve(platform, embedded: true, linux: () async => true,
        choice: true, ask: true), AccountBrowser.embedded);
    expect(await resolve(platform, embedded: true, linux: () async => true,
        choice: false, ask: true), AccountBrowser.system);
    expect(await resolve(platform, embedded: true, linux: () async => true,
        ask: true), isNull);
    expect(await resolve(platform, embedded: true, only: true,
        linux: () async => true), isNull);
    expect(await resolve(platform, embedded: true, linux: () async => throw StateError('missing')),
        AccountBrowser.systemOnly);
  });

  test('Linux offers no missing plugin or incompatible fallback', () async {
    expect(
      await resolve(TargetPlatform.linux, embedded: true),
      AccountBrowser.systemOnly,
    );
    expect(await resolve(TargetPlatform.linux, only: true), isNull);
  });
  test('system OAuth offers a tab only when supported', () async {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      expect(await resolve(platform), AccountBrowser.systemOnly);
      expect(await resolve(platform, tab: false), AccountBrowser.systemOnly);
      expect(
        await resolve(platform, tab: true, ask: true, choice: true),
        AccountBrowser.tab,
      );
      expect(
        await resolve(platform, tab: true, ask: true, choice: false),
        AccountBrowser.system,
      );
    }
  });
}
