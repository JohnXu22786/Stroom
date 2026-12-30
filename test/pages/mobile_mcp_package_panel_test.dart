import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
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
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('安装');
    await tap('取消');
    expect(calls, ['status']);
    await tap('安装');
    await tap('确认');
    expect(find.textContaining('1.0.0'), findsOneWidget);
    expect(find.textContaining('2.0 KB'), findsOneWidget);
    await tap('更新');
    await tap('确认');
    expect(find.textContaining('2.0.0'), findsOneWidget);
    await tap('卸载');
    await tap('确认');
    expect(find.text('未安装'), findsOneWidget);
    expect(calls, ['status', 'install', 'update', 'remove']);
  });

  testWidgets('busy panel cannot submit twice and retry only refreshes status',
      (tester) async {
    final gate = Completer<MobilePackageStatus>();
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MobileMcpPackagePanel(
                spec: 'server',
                manage: (action, spec) async {
                  calls.add(action);
                  if (action == 'install') return gate.future;
                  return (version: null, bytes: 0);
                }))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('安装'), findsNothing);
    gate.completeError(StateError('private data'));
    await tester.pumpAndSettle();
    expect(find.textContaining('private data'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(calls, ['status', 'install', 'status']);
    expect(find.text('未安装'), findsOneWidget);
  });
}
