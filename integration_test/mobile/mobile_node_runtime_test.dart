import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:stroom/services/mobile_node_runtime.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('starts, probes, stops, and restarts embedded Node Mobile', (
    tester,
  ) async {
    final runtime = MobileNodeRuntime();
    expect(
      runtime.isSupported,
      isTrue,
      reason: 'This integration test requires the opt-in mobile runtime build.',
    );
    final started = DateTime.now();
    try {
      await runtime.start();
      final health = await runtime.health();
      expect(health['version'], 'v26.15.1');
      final unicode = 'Stroom 学习 🙂';
      expect((await runtime.echo(unicode))['value'], unicode);
      final firstStartMs = DateTime.now().difference(started).inMilliseconds;

      await runtime.stop();
      await runtime.start();
      expect((await runtime.health())['version'], 'v26.15.1');
      debugPrint(
        'MOBILE_NODE_RUNTIME_METRICS platform=$defaultTargetPlatform '
        'first_start_to_probe_ms=$firstStartMs',
      );
    } finally {
      await runtime.shutdown();
    }
  });
}
