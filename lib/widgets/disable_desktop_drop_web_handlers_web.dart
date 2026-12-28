import 'package:web/web.dart' as web;

/// Disables the legacy desktop_drop 0.5.0 window property handlers.
///
/// That plugin version installs global handlers during plugin registration.
/// This app has no other project-owned consumers of these four properties;
/// our file drop target installs scoped capture listeners instead.
void disableDesktopDropWebHandlers() {
  web.window.ondrop = null;
  web.window.ondragenter = null;
  web.window.ondragover = null;
  web.window.ondragleave = null;
}
