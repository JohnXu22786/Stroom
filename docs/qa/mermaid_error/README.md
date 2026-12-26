# Historical Mermaid WebView error screenshots

These screenshots document the retired JavaScript renderer. Current native error and Retry behavior is tested in [the renderer interaction tests](../../../tests/widgets/mermaid_render_widget_interactive_test.dart).

These captures show the production `MermaidRenderWidget` rendered by Flutter's
CanvasKit renderer in headless Chromium, not a widget-test image or a mock
component drawing.

Capture conditions: 320 × 640 CSS pixels, device scale factor 1, text scale 1,
`en-US`, light theme. The long-error widget is 500 dp high with a horizontal
16 dp margin. The compact widget is 112 dp high and centered in the same
viewport. The long message is a deterministic simulated WebView diagnostic
injected through the widget's `@visibleForTesting` initial-error hook because
the web plugin does not forward JavaScript error callbacks in Chrome. The
short message uses the same injection hook. The error overlay, scroll view,
Retry button, and toolbar are the production component UI.

- [`mermaid-error-long-top-320x640.png`](mermaid-error-long-top-320x640.png): initial scroll position with the diagnostic extending below the viewport.
- [`mermaid-error-long-scrolled-320x640.png`](mermaid-error-long-scrolled-320x640.png): after scrolling the detail; scrolled diagnostic detail and Retry are visible while the toolbar stays at the top.
- [`mermaid-error-short-top-320x640.png`](mermaid-error-short-top-320x640.png): compact 112 dp error overlay with the toolbar and the existing short-message layout.
