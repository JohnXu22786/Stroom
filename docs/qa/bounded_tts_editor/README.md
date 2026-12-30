# Bounded TTS fullscreen editor title

The fullscreen TTS text editor keeps its localized title in the available
header width and preserves the close action at the trailing edge. The dialog
continues to use the native multiline `TextField` for editing.

- ![French fullscreen editor at 320 × 640, 1×, light theme](tts-editor-320x640-1x.png)
- [French title fitting at 320 × 640, 1× with no movement](tts-editor-title-fitting-320x640-1x.webm)
- [French title reveal at 320 × 640, 1× device scale and 2× text scale](tts-editor-title-reveal-320x640-2x.webm)

These captures show the actual `TTSCreatePage` fullscreen dialog, opened from
the production text field. `tool/qa/bounded_tts_editor_capture.dart` provides a
local TTS model fixture and uses its own `stroom_qa_bounded_tts_editor`
IndexedDB database; it makes no provider requests and does not synthesize or
save audio. The default fixture uses French, the light theme, normal text
scale, a 320 × 640 viewport, and a 1× device scale factor. Add `?scale=2.0` to
exercise the clipped title reveal. The widget test checks a fitting English
title at 700 × 640 and checks that text entered in the fullscreen field remains
in the page field after closing the dialog.

## Reproduce the local capture

Build the local fixture and serve it from localhost:

```sh
flutter build web --release --no-pub --target tool/qa/bounded_tts_editor_capture.dart --output /tmp/stroom-bounded-tts-editor-web --no-wasm-dry-run
python3 -m http.server 8765 --bind 127.0.0.1 --directory /tmp/stroom-bounded-tts-editor-web
```

Open `http://127.0.0.1:8765/` at 320 × 640 CSS pixels and device scale 1,
then select **Open TTS editor**. Add `?scale=2.0` to show the enlarged-title
state. The fixture uses a local provider definition only; it does not make
provider requests or save audio.
