import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'unified_files_browser_page.dart';

/// Unified entry point for the application's shared files library.
final fileTabOrderProvider = StateProvider<List<int>>((ref) => [0, 1, 2, 3]);

class FilesPage extends ConsumerWidget {
  const FilesPage({
    super.key,
    this.isVisible = true,
    this.isEmbeddedInHome = false,
  });

  /// Hidden Home shell pages keep their state but pause file-system watchers.
  final bool isVisible;
  final bool isEmbeddedInHome;

  @override
  Widget build(BuildContext context, WidgetRef ref) => UnifiedFilesBrowserPage(
        legacyTabOrder: ref.watch(fileTabOrderProvider),
        isVisible: isVisible,
        handleSystemBack: !isEmbeddedInHome,
      );
}
