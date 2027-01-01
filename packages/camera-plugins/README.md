# Stroom camera plugin patches

These local path overrides pin the camera platform plugins to the versions resolved by Stroom's `camera: ^0.11.3+3` dependency at the time this patch was made:

- `camera_android_camerax` 0.6.30
- `camera_avfoundation` 0.9.23+2

The upstream plugin source, changelogs, authorship files, and BSD licenses are retained in each package directory. Stroom uses a high (1280 × 720 target) CameraX/AVFoundation session for the live viewfinder. Android `ImageCapture` independently selects the highest available output size, with a rebind at the preview size if a device cannot bind the larger still stream. iOS keeps the video-data preview session at the requested preset and selects the active format's largest supported photo dimensions on iOS 16 and later; older iOS versions keep the plugin's high-resolution photo capture fallback.

The platform APIs can still choose smaller sizes based on the active lens, format, device limits, and concurrent use cases. A Flutter widget test cannot establish the sensor's actual output size, so verify captured dimensions on physical Android and iOS devices before making hardware-wide claims.
