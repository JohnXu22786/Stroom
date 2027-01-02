import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform;

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/browser_page.dart';
import 'package:stroom/services/browser_cookie_service.dart';

void main() {
  test('dedicated Windows login skips shared browser storage', () {
    expect(
        usesPrivateWebsiteStore(TargetPlatform.windows,
            web: false, dedicatedEnvironment: true),
        isTrue);
    expect(
        usesPrivateWebsiteStore(TargetPlatform.windows,
            web: true, dedicatedEnvironment: true),
        isFalse);
  });
  test('without a dedicated environment only WebKit has a private store', () {
    for (final platform in TargetPlatform.values) {
      expect(requestsWindowsPrivateMode(platform, web: true), isFalse);
      expect(requestsWindowsPrivateMode(platform, web: false),
          platform == TargetPlatform.windows);
      expect(usesPrivateWebsiteStore(platform, web: true), isFalse);
      expect(usesPrivateWebsiteStore(platform, web: false),
          {TargetPlatform.iOS, TargetPlatform.macOS}.contains(platform));
    }
  });
  test('cookie snapshots exclude Google sign-in cookies', () {
    final snapshot = BrowserCookieService.mergeCookieSnapshots([
      {'name': 'sid', 'domain': '.accounts.google.com', 'value': 'secret'},
      {'name': 'session', 'domain': 'google.co.uk', 'value': 'secret'},
      {'name': 'sid', 'domain': 'notgoogle.com', 'value': 'keep'},
    ], []);

    expect(snapshot, [
      {'name': 'sid', 'domain': 'notgoogle.com', 'value': 'keep'},
    ]);
  });
  group('BrowserCookieStorePreparation', () {
    test('shares preparation between initial load and address submission',
        () async {
      final preparationCompleter = Completer<bool>();
      var preparationCalls = 0;
      final cookiePreparation = BrowserCookieStorePreparation(() {
        preparationCalls++;
        return preparationCompleter.future;
      });
      final loadedUrls = <String>[];

      final initialLoad = navigateBrowserPageAfterCookiePreparation(
        prepareCookies: cookiePreparation.ensurePrepared,
        loadUrl: () async => loadedUrls.add('initial'),
      );
      var address = 'https://previous.example/';
      final addressSubmit = navigateBrowserPageFromAddress(
        requestedUrl: 'https://requested.example/page',
        previousAddress: address,
        currentUrl: address,
        updateAddress: (value) => address = value,
        prepareCookies: cookiePreparation.ensurePrepared,
        loadUrl: (url) async => loadedUrls.add(url),
        onNavigationFailure: () {},
      );

      expect(loadedUrls, isEmpty);
      final preparationCallsWhileWaiting = preparationCalls;

      preparationCompleter.complete(true);

      expect(await initialLoad, isTrue);
      expect(await addressSubmit, isTrue);
      expect(preparationCallsWhileWaiting, 1);
      expect(preparationCalls, 1);
      expect(loadedUrls,
          unorderedEquals(['initial', 'https://requested.example/page']));
      expect(address, 'https://requested.example/page');
    });
  });

  group('navigateBrowserPageFromAddress', () {
    test('restores the loaded URL and reports cookie preparation failure',
        () async {
      var address = 'https://attempted.example/page';
      var loadAttempts = 0;
      var failureSignals = 0;

      final navigated = await navigateBrowserPageFromAddress(
        requestedUrl: 'https://attempted.example/page',
        previousAddress: address,
        currentUrl: 'https://loaded.example/current',
        updateAddress: (value) => address = value,
        prepareCookies: () async => false,
        loadUrl: (_) async => loadAttempts++,
        onNavigationFailure: () => failureSignals++,
      );

      expect(navigated, isFalse);
      expect(address, 'https://loaded.example/current');
      expect(loadAttempts, 0);
      expect(failureSignals, 1);
    });

    test('restores the loaded URL and reports WebView load failure', () async {
      var address = 'https://attempted.example/page';
      var failureSignals = 0;

      final navigated = await navigateBrowserPageFromAddress(
        requestedUrl: 'https://attempted.example/page',
        previousAddress: address,
        currentUrl: 'https://loaded.example/current',
        updateAddress: (value) => address = value,
        prepareCookies: () async => true,
        loadUrl: (_) async => throw StateError('load failed'),
        onNavigationFailure: () => failureSignals++,
      );

      expect(navigated, isFalse);
      expect(address, 'https://loaded.example/current');
      expect(failureSignals, 1);
    });

    test('keeps the address unchanged when no page has loaded', () async {
      var address = 'attempted.example/page';
      var loadAttempts = 0;

      final navigated = await navigateBrowserPageFromAddress(
        requestedUrl: address,
        previousAddress: address,
        currentUrl: '',
        updateAddress: (value) => address = value,
        prepareCookies: () async => false,
        loadUrl: (_) async => loadAttempts++,
        onNavigationFailure: () {},
      );

      expect(navigated, isFalse);
      expect(address, 'attempted.example/page');
      expect(loadAttempts, 0);
    });

    test('preserves normalized address on successful navigation', () async {
      var address = 'https://loaded.example/current';
      final loadedUrls = <String>[];
      var failureSignals = 0;

      final navigated = await navigateBrowserPageFromAddress(
        requestedUrl: 'example.com/page',
        previousAddress: address,
        currentUrl: address,
        updateAddress: (value) => address = value,
        prepareCookies: () async => true,
        loadUrl: (url) async => loadedUrls.add(url),
        onNavigationFailure: () => failureSignals++,
      );

      expect(navigated, isTrue);
      expect(address, 'https://example.com/page');
      expect(loadedUrls, ['https://example.com/page']);
      expect(failureSignals, 0);
    });
  });

  group('BrowserPage redirect cookie tracking', () {
    late _HostOnlyCookiePlatform cookiePlatform;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'browser_cookie_retention': true,
      });
      BrowserCookieService.enableTestMode();
      cookiePlatform = _HostOnlyCookiePlatform();
      BrowserCookieService.cookiePlatform = cookiePlatform;
    });

    tearDown(BrowserCookieService.disableTestMode);

    test('persists cookies from intermediate main-frame redirect URLs',
        () async {
      // The start and final URLs mirror the top-level onLoadStart and
      // onLoadStop callbacks. Redirect hops arrive through
      // shouldOverrideUrlLoading before the final page load callbacks.
      noteBrowserPageNavigationUrl('https://start.example/start');
      trackBrowserPageRedirectUrl('https://intermediate.example/redirect-hop');
      noteBrowserPageNavigationUrl('https://final.example/final');

      await BrowserCookieService.persistCookiesToFile();

      expect(BrowserCookieService.visitedDomainsForTest,
          {'start.example', 'intermediate.example', 'final.example'});
      expect(cookiePlatform.queriedHosts,
          {'start.example', 'intermediate.example', 'final.example'});
      expect(cookiePlatform.queriedUrls,
          contains('https://intermediate.example/redirect-hop'));

      final persistedCookies = await BrowserCookieService.getCookiesFromFile();
      expect(
          persistedCookies.keys,
          containsAll(
              {'start.example', 'intermediate.example', 'final.example'}));
      expect(
          persistedCookies['start.example']!.single['value'], 'start.example');
      expect(persistedCookies['intermediate.example']!.single['value'],
          'intermediate.example');
      expect(
          persistedCookies['final.example']!.single['value'], 'final.example');
    });

    test('sensitive authorization redirects are not recorded', () async {
      final url = trackBrowserPageRedirectUrl(
        'https://login.example/device?user_code=private',
        sensitive: true,
      );

      expect(url, 'https://login.example/device?user_code=private');
      expect(BrowserCookieService.visitedDomainsForTest, isEmpty);
      expect(cookiePlatform.queriedHosts, isEmpty);
    });
  });
}

class _HostOnlyCookiePlatform extends Fake implements CookiePlatform {
  final queriedHosts = <String>{};
  final queriedUrls = <String>{};

  @override
  Future<List<Cookie>> getAllCookies() async => throw UnimplementedError();

  @override
  Future<List<Cookie>> getCookies({required WebUri url}) async {
    final urlString = url.toString();
    queriedUrls.add(urlString);
    final host = Uri.parse(urlString).host;
    queriedHosts.add(host);
    return [Cookie(name: 'session', value: host)];
  }
}
