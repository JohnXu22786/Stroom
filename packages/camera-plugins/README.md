# Stroom camera plugin patches

These local path overrides pin the camera platform plugins to the versions resolved by Stroom's `camera: ^0.11.3+3` dependency at the time this patch was made:

- `camera_android_camerax` 0.6.30
- `camera_avfoundation` 0.9.23+2

The upstream plugin source, changelogs, authorship files, and BSD licenses are retained in each package directory. Stroom uses a high (1280 × 720 target) CameraX/AVFoundation session for the live viewfinder. Android `ImageCapture` independently selects the highest available output size, with a rebind at the preview size if a device cannot bind the larger still stream. iOS keeps the video-data preview session at the requested preset and selects the active format's largest supported photo dimensions on iOS 16 and later; older iOS versions keep the plugin's high-resolution photo capture fallback.

The platform APIs can still choose smaller sizes based on the active lens, format, device limits, and concurrent use cases. A Flutter widget test cannot establish the sensor's actual output size, so verify captured dimensions on physical Android and iOS devices before making hardware-wide claims.

## Patch provenance and refresh

The source trees came from the published archives at `https://pub.dev/packages/camera_android_camerax/versions/0.6.30` and `https://pub.dev/packages/camera_avfoundation/versions/0.9.23%2B2`. To refresh either copy, download the exact published version, verify its SHA-256 against the package archive metadata, unpack it into this directory, then reapply the Stroom changes below. Keep the upstream version and license files intact and rerun the app camera tests plus the Android plugin test suite.

Stroom's Android delta is in `lib/src/android_camera_camerax.dart` and the corresponding resolution tests in `test/android_camera_camerax_test.dart`: preview/analysis stay at the requested preset; still capture uses the maximum selector and retries only an `IllegalArgumentException` with this session's use cases at the preview preset. Stroom's iOS delta is in `ios/camera_avfoundation/Sources/camera_avfoundation/DefaultCamera.swift`: the preview session remains bounded while photo output/settings use the active format's supported maximum dimensions on iOS 16+, with the legacy high-resolution flag only on older systems.
