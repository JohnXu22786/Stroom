import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../l10n/app_localizations.dart';

/// Refresh signal provider - increment to trigger a data reload of the files
/// sub-pages. The HomePage navigation increments this when the user enters
/// the files page; each sub-page listens to it and reloads its records and
/// folders without being recreated, so an open folder level is preserved.
final filesRefreshSignalProvider = StateProvider<int>((ref) => 0);

/// Provider that tracks the currently-active folder path in the Files page.
/// Empty string means root folder.
/// Each sub-page updates this via [FileManagerConfig.onCurrentFolderChanged].
/// The outer PopScope in [HomePage] reads this to decide navigation.
final filesPageCurrentFolderProvider = StateProvider<String>((ref) => '');

/// Signal provider for the outer PopScope in [HomePage] to request the active
/// file sub-page to navigate to its parent folder.
///
/// The HomePage PopScope handler reads [filesPageCurrentFolderProvider]:
/// - If non-empty (in subfolder): increment this counter → the active sub-page
///   watches this signal and triggers folder navigation to parent.
/// - If empty (at root): navigate to Home directly.
///
/// This approach avoids timing issues between multiple nested/sibling PopScope
/// widgets in the same route.
final filesPageNavigateToParentSignalProvider = StateProvider<int>((ref) => 0);

/// Per-tab reset signal providers.
/// Increment the value for a logical tab index to tell the corresponding
/// [FileManagerView] to reset its folder to root (go to home).
/// Used for the "double-tap same tab → reset to root" behavior.
final fileTabFolderResetSignalProvider =
    StateProvider.family<int, int>((ref, tabIndex) => 0);

/// Automatic loads have no awaiting button handler to report a failed scan.
Future<void> Function() listenForLibraryRefresh(
    BuildContext context, WidgetRef ref, Future<void> Function() load) {
  Future<void> refresh() async {
    if (!context.mounted) return;
    try {
      await load();
    } catch (error) {
      if (!context.mounted) return;
      final labels = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(labels.fileManagerRefreshFailed(error.toString())),
        action: SnackBarAction(label: labels.actionRetry, onPressed: refresh),
      ));
    }
  }

  WidgetsBinding.instance.addPostFrameCallback((_) => refresh());
  ref.listenManual(filesRefreshSignalProvider, (_, next) => refresh());
  return refresh;
}
