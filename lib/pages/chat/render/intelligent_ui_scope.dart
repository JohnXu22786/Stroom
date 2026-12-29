import 'package:flutter/material.dart';

/// Installed only for assistant answer segments with an actual skill receipt.
/// Never infer consent from the presence of a fence or from the skill catalog.
class IntelligentUiScope extends InheritedWidget {
  const IntelligentUiScope({
    super.key,
    required this.scopeId,
    required this.enabled,
    required this.onSubmit,
    required super.child,
  });

  final String scopeId;
  final bool enabled;
  final ValueChanged<String> onSubmit;

  @override
  bool updateShouldNotify(IntelligentUiScope oldWidget) =>
      oldWidget.enabled != enabled || oldWidget.scopeId != scopeId;
}
