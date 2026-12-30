/// Supply the matching registration at build time, never in source control.
abstract final class GoogleDesktopClients {
  static const ultraId = String.fromEnvironment('STROOM_GOOGLE_ULTRA_PORTAL_CLIENT_ID');
}
