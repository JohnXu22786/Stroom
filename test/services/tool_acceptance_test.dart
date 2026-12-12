import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import '../../integration_test/tool_acceptance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'tool acceptance passes with an isolated native SQLite fixture',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await verifyTools();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
