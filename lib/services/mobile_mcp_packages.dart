import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'mobile_node_runtime.dart';

typedef MobilePackageStatus = ({String? version, int bytes});

final _runtime = MobileNodeRuntime();
bool get mobilePackagesSupported => _runtime.isSupported;

// Only forward the registry spec. Server arguments can contain credentials.
String? mobilePackageSpec(String? command, List<String> args) {
  if (command != 'npx' || args.isEmpty) return null;
  final index = args.first == '-y' ? 1 : 0;
  if (index >= args.length) return null;
  final spec = args[index];
  if (spec.isEmpty || spec.startsWith('-')) return null;
  final separator = spec.indexOf('@', 1);
  final name = separator < 0 ? spec : spec.substring(0, separator);
  if (name == 'node_modules' ||
      !RegExp(r'^(?:@[a-z0-9-][a-z0-9._-]*/)?[a-z0-9-][a-z0-9._-]*$')
          .hasMatch(name)) {
    return null;
  }
  if (separator < 0) return spec;
  final selector = spec.substring(separator + 1);
  if (selector == 'latest') return spec;
  // The broker accepts exact SemVer (including prereleases), without builds.
  if (!RegExp(
          r'^(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$')
      .hasMatch(selector)) {
    return null;
  }
  final dash = selector.indexOf('-');
  if (dash >= 0 &&
      selector
          .substring(dash + 1)
          .split('.')
          .any(RegExp(r'^0[0-9]+$').hasMatch)) {
    return null;
  }
  return spec;
}

Future<MobilePackageStatus> manageMobilePackage(
    String action, String spec) async {
  final support = await getApplicationSupportDirectory();
  final root = Directory(path.join(support.path, 'mcp-packages'));
  if (action == 'status') return readMobilePackageStatus(root, spec);
  await _runtime.start();
  final result = await _runtime.request('package.manage', {
    'action': action,
    'root': root.path,
    'spec': spec,
  });
  if (result
      case {'name': String _, 'version': String? version, 'bytes': int bytes}
      when bytes >= 0) {
    return (version: version, bytes: bytes);
  }
  throw const FormatException('无效的 npm 包状态');
}

@visibleForTesting
Future<MobilePackageStatus> readMobilePackageStatus(
    Directory root, String spec) async {
  if (mobilePackageSpec('npx', ['-y', spec]) != spec) {
    throw const FormatException('Invalid npm package spec');
  }
  final separator = spec.indexOf('@', 1);
  final name = separator < 0 ? spec : spec.substring(0, separator);
  final package = Directory(path.join(root.path, name));
  if (!await package.exists()) return (version: null, bytes: 0);
  final resolvedRoot = await root.resolveSymbolicLinks();
  final resolvedPackage = await package.resolveSymbolicLinks();
  if (!path.isWithin(resolvedRoot, resolvedPackage)) {
    throw const FormatException('Installed npm package path escapes its root');
  }
  final manifest = File(path.join(package.path, 'package.json'));
  if (await FileSystemEntity.type(manifest.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return (version: null, bytes: 0);
  }
  final decoded = jsonDecode(await manifest.readAsString());
  if (decoded is! Map<String, dynamic> || decoded['name'] != name) {
    throw const FormatException('Invalid installed npm package manifest');
  }
  final version = decoded['version'];
  if (version is! String) {
    throw const FormatException('Invalid installed npm package version');
  }
  var bytes = 0;
  await for (final entity
      in package.list(recursive: true, followLinks: false)) {
    if (entity is File) bytes += await entity.length();
  }
  return (version: version, bytes: bytes);
}
