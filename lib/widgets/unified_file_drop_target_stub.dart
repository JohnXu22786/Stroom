import 'package:flutter/widgets.dart';

import 'unified_import_entry.dart';

Widget buildUnifiedWebDropTarget({
  required Widget child,
  required Future<void> Function(List<UnifiedImportEntry>) onDrop,
  required Future<void> Function(List<UnifiedImportEntry>) Function()?
      captureDropHandler,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )? onDropWithCancellation,
  required Future<void> Function(
    List<UnifiedImportEntry>,
    bool Function(),
    List<String>,
  )
          Function()?
      captureDropHandlerWithCancellation,
  required ValueChanged<Object>? onDropError,
  required bool enabled,
  required String Function(String, Set<String>) uniqueRootName,
}) =>
    child;
