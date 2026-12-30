import 'package:flutter/material.dart';

/// Surface used by chat action dialogs and bottom sheets in both themes.
Color chatActionSurfaceColor(ColorScheme colors) =>
    colors.brightness == Brightness.light
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerHigh;
