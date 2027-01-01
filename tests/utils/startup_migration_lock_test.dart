import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/startup_migration_lock.dart';

void main() {
  test('startup migration lock preserves the action result', () async {
    expect(
      await StartupMigrationLock.withLock(
        () async => 'done',
        hasPendingWork: () async => false,
      ),
      'done',
    );
  });
}
