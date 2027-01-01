/// Runs startup normally on platforms where migration is already single-user.
abstract final class StartupMigrationLock {
  static Future<T> withLock<T>(
    Future<T> Function() action, {
    required Future<bool> Function() hasPendingWork,
  }) =>
      action();
}
