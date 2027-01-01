# Camera capture metrics and fixture protocol

## Debug metrics

`InlineCameraCapture` emits `[CameraMetrics]` records only in debug builds. The
records contain phase names, front/back lens, JPEG format, preview and delivered
still dimensions, encoded byte count, elapsed milliseconds, and fallback error
type. They never include image bytes, source names, filesystem paths, camera
identifiers, or exception messages.

The capture timeline marks shutter feedback, native capture completion, frame
processing, file save, and review readiness. The return timeline marks the
preview handoff. `preview_available` means the Flutter camera session finished
initialization and reported a preview size; it does not claim that the texture
has presented a real sensor frame.

The Flutter camera API used here does not expose sensor-frame timestamps or
dropped preview-frame counts. RSS and thermal state also are not available from
this portable path. Collecting those values, and measuring the first real
sensor frame, requires platform instrumentation in a separate Android/iOS
change. The current metrics make those boundaries explicit instead of
reporting guesses.

## Repeatable moving-clock protocol

Use the same device, camera, orientation, lighting, and app build for each run.
Place a clock with a continuously moving seconds hand beside a static grid with
distinct corner colors. Record at least ten cycles of open, wait for preview,
press shutter, and inspect the editable still. Repeat for back and front lenses
and portrait and landscape orientations. Record each visible clock time at the
press and in the still, plus debug metric phases and dimensions. Keep the clock
and fixture out of logs and attach only locally reviewed, non-personal fixture
results to an engineering report.

The automated marked-image fixture covers a 12 MP 4:3 still cropped through a
16:9 preview to a 4:3 delivered image. Existing orientation fixtures cover
front/back transforms and both EXIF-tagged and already-rotated pixels. A
physical-device run is still needed to establish press-to-scene timing.

## Dependency path checked

The app requests `camera: ^0.11.3+3`. `pubspec.yaml` overrides
`camera_android_camerax` and `camera_avfoundation` to their in-repository
patches (`0.6.30` and `0.9.23+2` respectively), which separate viewfinder and
still resolution. This unit changes only the Flutter instrumentation and
fixtures; native plugin behavior remains unchanged.
