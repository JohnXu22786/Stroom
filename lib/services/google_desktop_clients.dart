/// Public OAuth identifier published by the Hermes desktop-config endpoint.
/// Only accept portal configuration matching this installed application.
abstract final class GoogleDesktopClients {
  static const ultraCallbackPort = 8787;
  static const ultraCallbackPath = '/oauth2callback';
  static const ultraId = String.fromEnvironment(
    'STROOM_GOOGLE_ULTRA_PORTAL_CLIENT_ID',
    defaultValue:
        '362107531596-6im69aj88ts1deig50d8gqr3b5k3664j.apps.googleusercontent.com',
  );
}
