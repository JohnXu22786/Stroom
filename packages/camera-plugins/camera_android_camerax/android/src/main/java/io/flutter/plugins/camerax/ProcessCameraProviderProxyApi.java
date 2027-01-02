// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package io.flutter.plugins.camerax;

import android.util.Log;
import androidx.annotation.NonNull;
import androidx.camera.core.Camera;
import androidx.camera.core.CameraInfo;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageCapture;
import androidx.camera.core.Preview;
import androidx.camera.core.ResolutionInfo;
import androidx.camera.core.UseCase;
import androidx.camera.core.resolutionselector.ResolutionSelector;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.core.content.ContextCompat;
import androidx.lifecycle.LifecycleOwner;
import com.google.common.util.concurrent.ListenableFuture;
import java.util.List;
import java.util.concurrent.ExecutionException;
import kotlin.Result;
import kotlin.Unit;
import kotlin.jvm.functions.Function1;

/**
 * ProxyApi implementation for {@link ProcessCameraProvider}. This class may handle instantiating
 * native object instances that are attached to a Dart instance or handle method calls on the
 * associated native class or an instance of that class.
 */
class ProcessCameraProviderProxyApi extends PigeonApiProcessCameraProvider {
  private static final String TAG = "CameraXDiagnostics";

  ProcessCameraProviderProxyApi(@NonNull ProxyApiRegistrar pigeonRegistrar) {
    super(pigeonRegistrar);
  }

  @NonNull
  @Override
  public ProxyApiRegistrar getPigeonRegistrar() {
    return (ProxyApiRegistrar) super.getPigeonRegistrar();
  }

  @Override
  public void getInstance(
      @NonNull Function1<? super Result<ProcessCameraProvider>, Unit> callback) {
    final ListenableFuture<ProcessCameraProvider> processCameraProviderFuture =
        ProcessCameraProvider.getInstance(getPigeonRegistrar().getContext());

    processCameraProviderFuture.addListener(
        () -> {
          try {
            // Camera provider is now guaranteed to be available.
            ResultCompat.success(processCameraProviderFuture.get(), callback);
          } catch (InterruptedException | ExecutionException e) {
            ResultCompat.failure(e, callback);
          }
        },
        ContextCompat.getMainExecutor(getPigeonRegistrar().getContext()));
  }

  @NonNull
  @Override
  public List<CameraInfo> getAvailableCameraInfos(ProcessCameraProvider pigeonInstance) {
    return pigeonInstance.getAvailableCameraInfos();
  }

  @NonNull
  @Override
  public Camera bindToLifecycle(
      @NonNull ProcessCameraProvider pigeonInstance,
      @NonNull CameraSelector cameraSelector,
      @NonNull List<? extends UseCase> useCases) {
    final LifecycleOwner lifecycleOwner = getPigeonRegistrar().getLifecycleOwner();
    if (lifecycleOwner != null) {
      // initializeCamera passes exactly [Preview, ImageCapture] in this order.
      // Other binds (including streaming and video) retain CameraX semantics.
      // Retry here so the Flutter texture and both Pigeon identities survive:
      // each rebind re-runs these same native filters with a smaller preview
      // first, then allows CameraX to negotiate the largest compatible still.
      // IllegalArgumentException also covers invalid selectors, so only the
      // specific unsupported-combination diagnostic may advance the filters.
      final UseCase[] cases = useCases.toArray(new UseCase[0]);
      if (cases.length != 2
          || !(cases[0] instanceof Preview preview)
          || !(cases[1] instanceof ImageCapture still)) {
        return pigeonInstance.bindToLifecycle(lifecycleOwner, cameraSelector, cases);
      }
      final ResolutionSelector view = preview.getResolutionSelector();
      final ResolutionSelector photo = still.getResolutionSelector();
      final boolean debug = getPigeonRegistrar().diagnosticsEnabled();
      Camera camera;
      while (true) {
        try {
          camera = pigeonInstance.bindToLifecycle(lifecycleOwner, cameraSelector, cases);
          break;
        } catch (IllegalArgumentException exception) {
          if (view == null
              || photo == null
              || !(view.getResolutionFilter() instanceof StillResolution viewFilter)
              || !(photo.getResolutionFilter() instanceof StillResolution photoFilter)
              || !StillResolution.retry(viewFilter, photoFilter, exception.getMessage())) {
            throw exception;
          }
          pigeonInstance.unbind(cases);
          if (debug) Log.d(TAG, "Retrying unsupported combination: " + photoFilter.stage());
        }
      }
      if (photo != null && photo.getResolutionFilter() instanceof StillResolution photoFilter) {
        photoFilter.allowNegotiation();
      }
      if (debug) {
        final ResolutionInfo viewInfo = preview.getResolutionInfo();
        final ResolutionInfo photoInfo = still.getResolutionInfo();
        Log.d(
            TAG,
            "Bound preview="
                + (viewInfo == null ? "pending" : viewInfo.getResolution())
                + " still="
                + (photoInfo == null ? "pending" : photoInfo.getResolution())
                + " requested capture mode="
                + still.getCaptureMode());
      }
      return camera;
    }

    throw new IllegalStateException(
        "LifecycleOwner must be set to get ProcessCameraProvider instance.");
  }

  @Override
  public boolean isBound(ProcessCameraProvider pigeonInstance, @NonNull UseCase useCase) {
    return pigeonInstance.isBound(useCase);
  }

  @Override
  public void unbind(
      ProcessCameraProvider pigeonInstance, @NonNull List<? extends UseCase> useCases) {
    pigeonInstance.unbind(useCases.toArray(new UseCase[0]));
  }

  @Override
  public void unbindAll(ProcessCameraProvider pigeonInstance) {
    pigeonInstance.unbindAll();
  }
}
