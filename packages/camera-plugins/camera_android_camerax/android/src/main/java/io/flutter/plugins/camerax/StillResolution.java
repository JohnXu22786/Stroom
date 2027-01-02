// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package io.flutter.plugins.camerax;

import android.util.Size;
import androidx.annotation.NonNull;
import androidx.camera.core.resolutionselector.ResolutionFilter;
import androidx.camera.core.resolutionselector.ResolutionSelector;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/** Session-local filters let CameraX retry without replacing the Flutter preview texture. */
final class StillResolution implements ResolutionFilter {
  private final boolean preview;
  private boolean fallback;

  StillResolution(boolean preview) {
    this.preview = preview;
  }

  static ResolutionSelector selector(ResolutionSelector source, boolean preview) {
    if (source.getResolutionStrategy() == null) {
      return source;
    }
    return new ResolutionSelector.Builder()
        .setAspectRatioStrategy(source.getAspectRatioStrategy())
        .setResolutionStrategy(source.getResolutionStrategy())
        .setResolutionFilter(new StillResolution(preview))
        .build();
  }

  @NonNull
  @Override
  public List<Size> filter(@NonNull List<Size> sizes, int rotationDegrees) {
    if (sizes.isEmpty()) return sizes;
    final List<Size> candidates = new ArrayList<>(sizes);
    if (!preview) {
      Collections.sort(candidates, (a, b) -> Long.compare(area(b), area(a)));
      return fallback ? candidates : Collections.singletonList(candidates.get(0));
    }

    // Preserve CameraX's 4:3 preference within the budget. If even the smallest
    // supported size exceeds it, keep that one rather than returning no sizes.
    final long budget = fallback ? 640 * 480 : 1280 * 720;
    for (int i = candidates.size() - 1; i >= 0; i--) {
      if (area(candidates.get(i)) > budget) candidates.remove(i);
    }
    if (candidates.isEmpty()) {
      candidates.add(Collections.min(sizes, (a, b) -> Long.compare(area(a), area(b))));
    }
    return candidates;
  }

  private static long area(Size size) {
    return (long) size.getWidth() * size.getHeight();
  }

  // After initialization, future binds (notably analysis + still) should
  // negotiate all compatible sizes, still ordered from largest to smallest.
  void allowNegotiation() {
    fallback = true;
  }

  String stage() {
    return fallback ? "small preview, negotiated still" : "small preview, max still";
  }

  static boolean retry(StillResolution preview, StillResolution still, String message) {
    if (message == null
        || !(message.contains("No supported surface combination")
            || message.contains("No supported resolution combination")
            || message.contains("No supported combination of surfaces"))) {
      return false;
    }
    if (!preview.fallback) {
      preview.fallback = true;
      return true;
    }
    if (!still.fallback) {
      still.fallback = true;
      return true;
    }
    return false;
  }
}
