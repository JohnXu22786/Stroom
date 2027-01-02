import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart';

class HomeNavigationTapBlocker {
  const HomeNavigationTapBlocker({
    required this.label,
    required this.onDismiss,
    this.scrimColor = Colors.transparent,
    this.onSwipeDismiss,
  });

  final String label;
  final VoidCallback onDismiss;
  final Color scrimColor;
  final VoidCallback? onSwipeDismiss;
}

class HomeNavigationModalController {
  final _active = ValueNotifier<HomeNavigationTapBlocker?>(null);
  final _blockers = <Object, HomeNavigationTapBlocker>{};

  ValueListenable<HomeNavigationTapBlocker?> get active => _active;

  void register(Object owner, HomeNavigationTapBlocker blocker) {
    _blockers.remove(owner);
    _blockers[owner] = blocker;
    _publish();
  }

  void unregister(Object owner) {
    if (_blockers.remove(owner) != null) _publish();
  }

  void _publish() {
    _active.value = _blockers.isEmpty ? null : _blockers.values.last;
  }

  void dispose() {
    _blockers.clear();
    _active.dispose();
  }
}

class HomeNavigationModalScope extends InheritedWidget {
  const HomeNavigationModalScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final HomeNavigationModalController controller;

  static HomeNavigationModalController? maybeOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<HomeNavigationModalScope>()
      ?.controller;

  @override
  bool updateShouldNotify(HomeNavigationModalScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}
