// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/mobile_mcp_package_panel.dart';
import 'package:stroom/services/mobile_mcp_packages.dart';

void main() {
  test('package status reads local files without starting the runtime',
      () async {
    final root = await Directory.systemTemp.createTemp('stroom-node-status-');
    addTearDown(() => root.delete(recursive: true));
    final package = Directory('${root.path}/@team/server');
    await package.create(recursive: true);
    await File('${package.path}/package.json')
        .writeAsString('{"name":"@team/server","version":"1.2.3"}');
    await File('${package.path}/index.js').writeAsString('echo');

    final installed =
        await readMobilePackageStatus(root, '@team/server@latest');
    expect(installed.version, '1.2.3');
    expect(installed.bytes, greaterThan(0));
    final missing = await readMobilePackageStatus(root, 'missing');
    expect(missing.version, isNull);
    expect(missing.bytes, 0);
  });

  test('package status rejects invalid specs and symlinks outside its root',
      () async {
    final root = await Directory.systemTemp.createTemp('stroom-node-root-');
    final outside =
        await Directory.systemTemp.createTemp('stroom-node-outside-');
    addTearDown(() => root.delete(recursive: true));
    addTearDown(() => outside.delete(recursive: true));
    await Link('${root.path}/server').create(outside.path);

    await expectLater(
      readMobilePackageStatus(root, '../outside@latest'),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      readMobilePackageStatus(root, 'server@latest'),
      throwsA(isA<FormatException>()),
    );
  });

  test('only accepts a registry package after the supported npx options', () {
    expect(
        mobilePackageSpec('npx', ['-y', '@team/server@1.2.3', '--port', '3']),
        '@team/server@1.2.3');
    expect(mobilePackageSpec('npx', ['server@latest']), 'server@latest');
    expect(mobilePackageSpec('npx', ['server@1.2.3-beta.2']),
        'server@1.2.3-beta.2');
    expect(mobilePackageSpec('node', ['server']), isNull);
    for (final args in <List<String>>[
      [],
      ['-y'],
      ['--package', 'other'],
      ['../server'],
      ['https://example.org'],
      ['pkg@'],
      ['pkg,other'],
      ['node_modules'],
      ['Server'],
      ['server@next'],
      ['server@1.2'],
      ['server@01.2.3'],
      ['server@1.2.3-01'],
      ['@../pkg']
    ]) {
      expect(mobilePackageSpec('npx', args), isNull, reason: args.toString());
    }
  });

  testWidgets(
      'narrow panel confirms each mutation and shows resulting version and bytes',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    const spec = '@team/long-mobile-server-name@latest';
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        theme: ThemeData.dark(),
        home: Scaffold(
            body: ListView(children: [
          MobileMcpPackagePanel(
              spec: spec,
              manage: (action, requested) async {
                expect(requested, spec);
                calls.add(action);
                return switch (action) {
                  'install' => (version: '1.0.0', bytes: 2048),
                  'update' => (version: '2.0.0', bytes: 3072),
                  _ => (version: null, bytes: 0),
                };
              }),
        ]))));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Install');
    await tap('Cancel');
    expect(calls, ['status']);
    await tap('Install');
    await tap('Confirm');
    expect(find.textContaining('1.0.0'), findsOneWidget);
    expect(find.textContaining('2.0 KB'), findsOneWidget);
    await tap('Update');
    await tap('Confirm');
    expect(find.textContaining('2.0.0'), findsOneWidget);
    await tap('Remove');
    await tap('Confirm');
    expect(find.text('Not installed'), findsOneWidget);
    expect(calls, ['status', 'install', 'update', 'remove']);
  });

  testWidgets('busy panel retries a failed install without exposing errors',
      (tester) async {
    final gate = Completer<MobilePackageStatus>();
    final calls = <String>[];
    var installCount = 0;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        home: Scaffold(
            body: MobileMcpPackagePanel(
                spec: 'server',
                manage: (action, spec) async {
                  calls.add(action);
                  if (action == 'install') {
                    installCount++;
                    if (installCount == 1) return gate.future;
                    return (version: '1.0.0', bytes: 512);
                  }
                  return (version: null, bytes: 0);
                }))));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Install'));
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Install'), findsNothing);
    gate.completeError(StateError('private data'));
    await tester.pumpAndSettle();
    expect(find.textContaining('private data'), findsNothing);
    expect(find.text('Retry install'), findsOneWidget);
    await tester.tap(find.text('Retry install'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(calls, ['status', 'install', 'install']);
    expect(find.text('Installed 1.0.0 · 512 B'), findsOneWidget);
  });

  testWidgets(
      'English package panel explains platform incompatibility and retry',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: MobileMcpPackagePanel(
          spec: 'server@latest',
          manage: (action, spec) async {
            calls.add(action);
            if (action == 'status') {
              throw PlatformException(code: 'MCP_PACKAGE_RESOLUTION');
            }
            return (version: null, bytes: 0);
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Local npm package'), findsOneWidget);
    expect(
        find.text(
            'This package or one of its dependencies may not support this device. Check package compatibility and version.'),
        findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, ['status', 'status']);
  });

  testWidgets('English status progress uses an English label', (tester) async {
    final status = Completer<MobilePackageStatus>();
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: MobileMcpPackagePanel(
          spec: 'server@latest',
          manage: (_, _) => status.future,
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Working: Checking package status…'), findsOneWidget);
    status.complete((version: null, bytes: 0));
    await tester.pumpAndSettle();
  });

  testWidgets('TLS package errors point to npm connectivity', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: MobileMcpPackagePanel(
          spec: 'server@latest',
          manage: (_, _) async => throw PlatformException(
              code: 'NODE_BROKER_ERROR', message: 'MCP_PACKAGE_TLS'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Could not reach npm. Check your connection and retry.'),
        findsOneWidget);
  });

  testWidgets('npm HTTP errors point to package access', (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: MobileMcpPackagePanel(
          spec: 'server@latest',
          manage: (_, _) async => throw PlatformException(
              code: 'NODE_BROKER_ERROR', message: 'MCP_PACKAGE_HTTP'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(
        find.text(
            'npm rejected the request. Check the package name and access, then retry.'),
        findsOneWidget);
  });

  testWidgets('Chinese install controls work in dark large-text layout',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData.dark(),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.7)),
        child: Scaffold(
          body: ListView(
            children: [
              MobileMcpPackagePanel(
                spec: 'server@latest',
                manage: (action, spec) async {
                  calls.add(action);
                  return action == 'install'
                      ? (version: '1.0.0', bytes: 512)
                      : (version: null, bytes: 0);
                },
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('安装'));
    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();

    expect(calls, ['status', 'install']);
    expect(find.textContaining('已安装 1.0.0'), findsOneWidget);
  });
}
