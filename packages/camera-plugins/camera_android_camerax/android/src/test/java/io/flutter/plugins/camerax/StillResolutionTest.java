// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package io.flutter.plugins.camerax;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import android.util.Size;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

@RunWith(RobolectricTestRunner.class)
public class StillResolutionTest {
  @Test
  public void keepsMaximumStillUntilSmallerPreviewAlsoFails() {
    final StillResolution preview = new StillResolution(true);
    final StillResolution still = new StillResolution(false);
    final Size maximum = new Size(4000, 3000);
    final Size next = new Size(3264, 2448);
    final Size small = new Size(640, 480);
    final Size preferred = new Size(960, 720);
    final List<Size> previews = Arrays.asList(maximum, preferred, small);
    final List<Size> stills = Arrays.asList(next, maximum);
    assertEquals(Arrays.asList(preferred, small), preview.filter(previews, 0));
    assertEquals(Collections.singletonList(maximum), still.filter(stills, 0));
    assertFalse(StillResolution.retry(preview, still, "No camera available"));
    assertTrue(StillResolution.retry(preview, still, "No supported surface combination"));
    assertEquals(Collections.singletonList(small), preview.filter(previews, 0));
    assertEquals(Collections.singletonList(maximum), still.filter(stills, 0));
    assertTrue(StillResolution.retry(preview, still, "No supported surface combination"));
    assertEquals(Arrays.asList(maximum, next), still.filter(stills, 0));
    assertFalse(StillResolution.retry(preview, still, "No supported surface combination"));
  }
}
