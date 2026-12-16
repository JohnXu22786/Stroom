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
  }) async {
    var prompts = 0;
    final browser = await chooseAccountBrowser(
      platform: platform,
      web: web,
      embedded: embedded,
      embeddedOnly: only,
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
