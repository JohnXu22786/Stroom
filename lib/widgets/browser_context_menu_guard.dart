import 'dart:ui' show Offset;

import 'browser_context_menu_guard_stub.dart'
    if (dart.library.html) 'browser_context_menu_guard_web.dart'
    as platform;

/// Prevents the native web context menu only for registered active app areas.
abstract final class BrowserContextMenuGuard {
  static void register(Object token, bool Function(Offset position) contains) =>
      platform.register(token, (x, y) => contains(Offset(x, y)));

  static void unregister(Object token) => platform.unregister(token);
}
