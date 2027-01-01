# Camera capture metrics and fixture protocol

## Reading the capture path

The inline camera requests a high-resolution viewfinder preset independently
of the still size. The patched CameraX and AVFoundation plugins negotiate
actual sizes with the device. Record fallback sizes separately.

Debug builds emit `[CameraMetrics]` events. Keep only phase, timing, lens,
dimensions, byte count, format and error type in reports. Never log photos,
paths, identifiers or exception messages.

- `preview_available` records session readiness, not the first displayed frame.
- `shutter_pressed` starts at the accepted Flutter tap. The app calls
  `takePicture` before scheduling the shutter flash. Neither event measures
  physical contact or visible feedback.
- `native_capture_complete` measures elapsed time from the tap to the
  completed camera request, including plugin overhead. It is not exposure time.
- `still_bytes_ready`, `still_source_dimensions` and `editable_ready` trace
  the source and review path. Review uses a bounded decode. Confirmation
  hands a preview to the composer while final export and import finish.
  Measure attachment readiness separately and inspect the exported file.

## Paired device runs

Compare baseline and candidate profile builds on the same Android and iOS
devices. Record device model, OS, revision, lens, orientation, lighting,
flash setting and thermal state. Run 20 shots per condition for front/back,
portrait/landscape, 12 MP and 48 MP where supported, bright and low light,
flash off/on where available, and cold launch versus warm retake. Restart
for each cold shot. Report unsupported combinations, failures and retries.
Use separate diagnostic runs for debug logs.

1. Frame a continuously updating millisecond clock and a grid with four
   distinct corner markers. Fix distance and zoom. Film both the same clock
   and the phone's shutter, finger and display together at high frame rate.
   Record display refresh and recording frame intervals as timing limits.
2. Read the clock at first contact, release, first visible feedback and
   editable review. Read that same clock in the final saved scene. Record
   unreadable samples separately. Compute signed scene offsets in ms as
   saved minus contact and saved minus release. Preserve negative values.
3. Report p50 and p95 per condition for both signed offsets and their
   absolute values (take absolute values before sorting). Use nearest ranks
   10 and 19 for 20 valid samples. Report contact-to-feedback p95 (target
   ≤100 ms), release-to-feedback, review and attachment delays separately
   from native request latency. Never substitute a callback for scene time.
4. Count distinct moving preview frames per second (target 30 fps). Compare
   preview, review and export corner positions, crop, rotation and mirroring.
   Record preview, source and exported pixel sizes and file bytes. Measure
   idle, peak and post-retake memory with Android Studio or Instruments.
5. Try rapid double taps, retake, rotate, crop, cancel during export and
   confirm again. Check that only the intended photo attaches and sending
   stays blocked while the attachment is pending.

The automated 12 MP marked-image and EXIF fixtures exercise geometry.
Widget and composer tests use fake sessions. Physical timing, delivered
sensor resolution, sustained frame rate and memory require device runs.
