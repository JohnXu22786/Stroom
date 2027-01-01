import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/startup_migration_lock_stub.dart';

void main() {
  test('native startup lock leaves the single-process action unchanged',
      () async {
    var ran = false;
    final result = await StartupMigrationLock.withLock(
      () async {
        ran = true;
        return 42;
      },
      hasPendingWork: () async => true,
    );

    expect(result, 42);
    expect(ran, isTrue);
  });
}
