import 'dart:convert';
import 'dart:html' as html;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';

// The neighboring symlinks expose the tracked suite and worker asset to the
// Flutter Web test server.
import 'startup_check_service_test_source.dart' as checks;

void main() {
  checks.loadStartupValidationWorkerSourceForTesting = () =>
      html.HttpRequest.getString(
        Uri.base.resolve('/startup/data_integrity_json_worker.js').toString(),
      );
  // Startup reads through the async API, while fixtures use the legacy API.
  // Register both against the same localStorage namespace.
  SharedPreferencesPlugin.registerWith(null);
  checks.main(setInitialPreferences: (values) {
    SharedPreferences.resetStatic();
    final storage = html.window.localStorage;
    for (final key
        in storage.keys.where((k) => k.startsWith('flutter.')).toList()) {
      storage.remove(key);
    }
    values.forEach((key, value) {
      storage['flutter.$key'] = jsonEncode(value);
    });
  });
}
