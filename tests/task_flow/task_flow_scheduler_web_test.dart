import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:stroom/task_flow/services/task_flow_execution_service.dart';

void main() {
  test('default execution service can create and use its scheduler', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(() => container.read(taskFlowExecutionServiceProvider),
        returnsNormally);

    final scheduler = container.read(taskFlowSchedulerProvider);
    await scheduler.acquire('web-default', 1);
    expect(scheduler.holds('web-default'), isTrue);
    scheduler.release('web-default');
  });
}
