# Stroom UI guidelines

This guide documents the current first-party Flutter UI in `lib/` and the in-repository [`streaming_markdown` package](../packages/streaming_markdown/README.md). It records established patterns and review expectations; it is not a redesign specification. Search those roots and every affected call site before changing a component. The external math component is owned elsewhere and is outside this guide's implementation scope.

For menu and dropdown call sites, see the [popup and dropdown inventory](ui-popup-dropdown-inventory.md). Coding agents should also read the repository [`AGENTS.md`](../AGENTS.md); human contributors can start at [`CONTRIBUTING.md`](../CONTRIBUTING.md).

## 1. Design foundations

### Theme and color

Stroom uses Material 3. [`lib/application.dart`](../lib/application.dart) builds light and dark `ColorScheme`s from platform Dynamic Color when both dynamic schemes are available. If they are not, it falls back to `ColorScheme.fromSeed` with `Colors.blue`, including a dark blue-seeded scheme. Respect the selected light, dark, or system theme; don't replace this path with fixed light-only colors.

Use semantic `ColorScheme` roles for interface meaning: `primary` for the main action or selection, `onSurface` for primary text, `onSurfaceVariant` for supporting content, `outline` and `outlineVariant` for boundaries, `surface` and the `surfaceContainer*` family for layers, and `error` / `onError` for destructive or invalid states. Prefer these roles over literal gray, black, white, or red values.

Some non-semantic accents are intentional. Preserve folder amber, file/media-type colors, task status and category accents, and media controls that need contrast over imagery. Keep those scoped to the object or content they identify; do not reuse a category color as a general UI state color. Check contrast in both theme modes.

The app has no comprehensive first-party color-token layer: the Material color scheme is the shared semantic system, while some feature accents remain local to their components.

### Shape, spacing, borders, and elevation

These are component-role examples confirmed in the merged UI consistency changes. They are a guide to comparable surfaces, not a demand that every widget use one number.

| Role | Current pattern | Notes |
|---|---|---|
| Compact inset, icon plate, or nested control | 8 dp radius | Preserve smaller purpose-built geometry where density or content clipping calls for it. |
| Card, menu, or larger surface | 16 dp radius | Menus use the shared [`StroomMenuStyle`](../lib/widgets/stroom_menu_style.dart). Purpose-built capsules remain valid. |
| Layout rhythm | 4 dp based | Use the smallest step for compact local alignment and larger multiples for distinct groups. There is no global spacing-token class. |
| Provider helper-text gap | 8 dp | A merged comparable-control spacing correction. |
| Task-card header and major-detail separation | 12 dp | Keep 12 dp for these larger group boundaries; don't apply it to every row. |
| Shared `TaskSummary` header | 10 dp | Used at all widths across task summaries, including Task Flow run cards. Keep 12 dp at major detail boundaries inside expanded content. |
| Dense inline/control inset | 2–4 dp gaps and 10 dp control insets | These are intentional compact exceptions, not values to normalize mechanically. |
| Static card elevation | 0 dp in both themes | Structure comes from surface and outline, not a default floating shadow. |
| Anki review card | 0.5 dp with `outlineVariant` | A subtle, feature-specific distinction. |
| Audio floating text-selection toolbar | 4 dp | It is an overlay and should read above page content. |

`lib/application.dart` applies zero elevation to the shared Material `CardThemeData` in light and dark themes. `lib/widgets/stroom_menu_style.dart` owns shared popup surface/shape treatment; other component radii and spacing are still set at their call sites. Search before introducing a new token or assuming a value is global. For a new repeated pattern, first establish the role and verify all current callers, then centralize only when the codebase supports a shared owner.

### Typography

Use the active theme's text roles for comparable UI: `bodyMedium` is 14 px for ordinary form text; `labelLarge` is 14 px for emphasized labels and buttons; and `titleMedium` is 16 px for block-editor headings. These are Flutter logical pixels, often referred to as dp in UI discussion. Keep numeric and monospaced content such as 13 px values where compact precision matters, plus other context-specific dense text. Do not remove the hierarchy by setting every text element to one size. Avoid hard-coded text color when a role can carry the semantic color.

The app does not define a complete custom global `textTheme`; read the nearest theme and current comparable widgets before adding local styles. Let text scaling and localization expand layout naturally.

### Constrained display labels

Apply this rule to compact first-party labels and summaries in finite width, line-count, or height slots across `lib/` and `packages/streaming_markdown/`, including navigation tabs, dropdown options and selected values, buttons, chips, card and list labels, compact form/helper labels, bounded metadata, and dialog titles. Essential explanatory content on detail and information pages is not a compact label: keep it fully expanded, naturally wrapped, and reachable by scrolling rather than placing it in a clipped slot. Treat a fixed limit on a compact label as a candidate even when the current English or Chinese value happens to fit: measure the actual localized string with the current width, text scale, direction, and style. Use [`ConstrainedText`](../lib/widgets/constrained_text.dart) for labels that can be clipped. If the complete current string fits, keep it stationary and visually identical, including its original alignment; only a measured clip starts motion. Single-line labels use the bidirectional horizontal marquee; multi-line labels keep their wrapping and reveal clipped lines vertically. For controls that contain text, keep the current size as a minimum and let the control or its containing region grow or scroll when the active text scale needs more room. Let compact rows wrap or stack when their measured contents no longer fit inline. Preserve focus, selection, keyboard, and touch behavior, and expose the complete value as one semantic label. Never shrink text or add language-specific shortening to avoid overflow.

On Home, keep Recent tasks and Task flows above the tools. Place the two sections side by side on wide screens. Keep the localized All tools heading above the tool grid and list at every screen width. Start in grid view; keep the icon toggle at the top right, and persist the user's choice between grid and list. List rows show each tool's localized title and description. Keep tools in the same order in every language. In grid view, use two columns below 320 dp, three at 320–359 dp and four from 360 dp, based on viewport width alone. Give each grid tool one centered title without a subtitle. Align icons across each row and allow titles to wrap naturally up to two lines. Keep both one-line and two-line titles stationary when they fit. Only when the measured title exceeds two lines should `ConstrainedText` reveal the remaining lines vertically, with the same timing, reduced-motion and visibility behavior as other compact labels. Let rows grow with text scaling and keep the whole page scrollable.

For static labels inside `InputDecoration`, pass the localized text through `label: ConstrainedText(...)` when it occupies a finite field slot; leave the editable text itself as a native `TextField` so caret following and selection remain unchanged.

The [constrained-text inventory](ui-constrained-text-inventory.csv) lists every source file found by the latest hard-limit, text-widget, and finite-layout scans across the current `main` snapshot and the Stage 2 rollout. It records scan signals and the disposition of verified additions; generic layout hits remain candidates until actual text clipping is confirmed.

Overflowing labels remain still for 1 second when first laid out, then move bidirectionally at 24 logical px/s by default, reversing at the actual text start and end without traversing extra blank space. For horizontal and vertical reveal, pause for 2 seconds at each actual text endpoint before reversing. The first 1-second still period is independent of these endpoint pauses. Honor reduced-motion settings and pause motion while the containing view is hidden. Do not shrink text for individual translations.

Choose the amount of text shown by the role of the content and what the user needs to do with it, not by source-string length, locale, or whether it happens to fit in English. In compact settings and navigation list rows, a heading is generally one line; reveal it horizontally only when measurement shows actual clipping. A concise descriptive summary usually gets up to two visible lines and wraps naturally; if it exceeds its available height, reveal the clipped lines vertically. Two lines are a common compact-row treatment, not a global height rule. Keep row density and established typography, alignment, and controls intact.

On detail and information pages, keep explanations needed to understand a feature, compare choices, understand consequences, check prerequisites or limitations, consider battery or security impacts, or complete an action fully expanded. Let this content wrap naturally and use page or content scrolling to reach it; do not make users wait for an animation to read decision-critical information. A short summary may appear in a compact row, but it does not replace essential detail-page content. At narrow widths, let rows and page content reflow; stack controls when needed to preserve readable text and operable controls. A description, helper, or subtitle placed in an explicitly finite single-line slot as a compact label is constrained even when it reads as prose; otherwise, prose and content bodies that are not explicitly line-bounded should wrap naturally or scroll. For clipped multi-line labels, retain their line wrapping and reveal the clipped lines vertically. Editable inputs retain native caret-follow behavior; never animate typed content or code/document bodies as labels.

## 2. App shell, navigation, and page layout

- Follow the responsive app shell in [`lib/pages/home_page_navigation.dart`](../lib/pages/home_page_navigation.dart) and the page's existing navigation structure. The app uses different navigation affordances across available widths/orientations; don't assume a phone-width bottom bar is the only layout.
- The icon-only bottom bar and labeled side rail share the same four destinations and selection behavior. Home uses the MingCute 24px home-4-line and home-4-fill icons; Chat, Files, and Settings use Phosphor. Use a 24 dp regular icon in `onSurfaceVariant` when inactive. On selection, show the filled icon in `onSurface` on a 66 × 40 dp `surfaceContainerHighest` pill. Crossfade only the incoming and outgoing icons and animate their pill colors over 200 ms. Switch immediately with reduced motion. Keep one localized accessible name per destination, show the labels on the rail and allow the rail to scroll in short windows. Preserve the selected page across rotation.
- Keep page title, back navigation, and page-level actions in the established app bar/header region. Put actions that apply to a section or item at that scope rather than duplicating global actions in the body.
- Keep a page app bar's background color and visual color state unchanged while scrollable content moves beneath it. Use the established theme color consistently before and after scrolling; configure scroll-under styling so it does not introduce a color or tint change.
- Respect system safe areas, keyboard insets, scrollable content bounds, and platform-specific back behavior. Check portrait and landscape or narrow and wide layouts when the page supports them.
- Use consistent section spacing and alignment within one screen. Don't nest redundant cards, borders, and shadows around content already grouped by a parent surface.
- When adding a page, follow route and shell conventions in the existing page family; search for the route, title, navigation entry and all links to that page.

## 3. Shared components and common states

### Surfaces, rows, and grids

Use a card for a meaningful group, not as decoration around each control. Static cards are flat by default; use a semantic outline or surface layer where grouping needs a visible edge. Keep the interactive hit area and ink/ripple clip aligned to the visible shape. For dense rows use existing list tiles or shared row builders, maintain a clear primary/secondary text hierarchy, and place trailing controls consistently.

The file browser is a major grid/list example: [`lib/widgets/file_manager_view.dart`](../lib/widgets/file_manager_view.dart). Match thumbnail, text and menu spacing to the selected density and preserve the same action affordances when switching between grid and list views.

### Toolbars and actions

Give each region one clear primary action. Keep routine actions together and distinguish destructive actions with error semantics and, in menus, a divider when mixed with routine choices. Use an icon-only control only when its meaning is clear to assistive technology and an accessible tooltip/label is available. Avoid duplicate controls for the same action in a header and body unless the layout makes that distinction useful.

### Loading, empty, error, and selected states

Every data-backed page or component should have an intentional loading, empty, populated, and failure state where applicable. Use concise next-step copy in empty states, semantic supporting/error colors, and preserve layout stability while content changes. Show selection visibly and expose it semantically; don't signal state by color alone. Disable actions that cannot currently succeed and explain why when the reason is not obvious.

## 4. Forms and selection controls

Text fields, provider/model forms, OCR/ASR/TTS selectors, configuration editors, and task-flow editors should share label, helper, error, and spacing patterns with nearby forms. Prefer a persistent label over a placeholder-only field when users must remember what the value means. Keep validation next to the invalid input, preserve entered values when validation fails, and avoid resetting unrelated fields after a selection.

Use the control that matches the amount and type of choice: text input for free-form values, a switch for an immediate binary setting, radio/segmented choice for a small mutually exclusive set, chips for compact tags or filters, and a dropdown for a longer/selectable list. Tabs switch between peer content sections. Sliders are for continuous or ordered values and need a readable current value. Provide visible selected, disabled, focus, and validation states. Keep provider and model controls consistent across OCR, ASR, TTS, and chat configuration unless the workflow requires a genuine difference.

Check helper/error text at large text scale and in longer translations. Keep touch targets operable and don't make a text label and its nested control compete for the same tap.

## 5. Menus, dialogs, sheets, and feedback

The shared menu style is in [`lib/widgets/stroom_menu_style.dart`](../lib/widgets/stroom_menu_style.dart), attached to both themes in [`lib/application.dart`](../lib/application.dart). It uses `surfaceContainerHigh`, transparent surface tint, 16 dp corners, and a 0.5 dp `outlineVariant` stroke at 35% alpha; the Material 3 `DropdownMenu` style uses 8 dp elevation. Legacy `DropdownButton` widgets do not inherit a global menu radius, so the 33 current legacy call sites set the shared surface and radius locally. See the complete current [call-site inventory](ui-popup-dropdown-inventory.md).

Use a popup for a short set of contextual actions or a compact selection. Use a dialog when the user must decide or enter focused information before continuing. Use a bottom sheet for a larger contextual picker or content that benefits from a tall, scrollable surface. Use an island feedback surface for brief, non-blocking feedback, including items with a short action. Persistent warnings need a more visible banner or inline state. Tooltips explain controls without replacing visible labels.

### All brief feedback uses the island surface

New producers should use `StroomFeedback.status` from the public
[`StroomFeedback` guide](feedback.md) for brief, temporary feedback. Existing
low-level `IslandFeedback.showText` and `IslandFeedback.show` callers, including
`packages/streaming_markdown/`, use the same shared island surface. This
includes routine success and information messages such as “Image imported” or
“Photo added”, plus brief warnings and errors. Do not use `SnackBar`,
`ScaffoldMessenger.showSnackBar`, Toast APIs, or custom temporary bottom
surfaces for feedback. This rule covers all transient feedback, including
messages that used to appear as bottom banners.

Island feedback is local, short-lived visual feedback. It is not a notification:
it does not create an inbox entry, history, notification permission request, or
system notification. Use a severity kind (`success`, `info`, `warning`, or
`error`) that matches the result. Routine success and information messages use
the component's brief default dwell; warnings and errors remain visible longer.
The component honors accessible navigation with a longer minimum dwell. Any
feedback with an action must remain visible for at least 5 seconds so the
action can be read and reached. Keep messages concise, and supply a batch
message builder for repeated compatible updates instead of flooding the user
with a queue of identical confirmations.

When progress, retry, and result states belong to one asynchronous operation,
keep the returned `StroomStatusHandle` (or the low-level `IslandFeedbackHandle`
for an existing compatibility caller) and update that same handle. This preserves its pill and queue position; do not identify an
operation by matching visible text or a page-wide key. An action callback can
update the same handle synchronously to progress before it starts another
`await`. The handle becomes inert after its item is dismissed or replaced.

Keep the shell centered as it resizes over 260 ms with cubic easing. Fade
out stale content before revealing the new text. On narrow screens or with
large text, include the stacked action row in the size transition. Respect
the system reduced-motion preference.

Errors and actionable feedback take priority over queued routine confirmations.
An error may replace queued routine feedback; action items are presented ahead
of routine items. Do not use transient feedback for a condition that must stay
visible or requires a decision. Show persistent validation and status inline,
or use an explicit dialog when the user must decide or enter information before
continuing.

For new asynchronous producers or work that can dismiss its route, capture the
root navigation scope before starting with
`final feedback = StroomFeedback.capture(context);`, then call
`feedback.status(...)` when the work completes. Existing low-level callers may
continue to use `IslandFeedback.capture(context)` with `showText` or `show`. Do
not retain a `BuildContext` across an `await`. Keep content accessible: provide
clear text, use the semantic severity, preserve readable wrapping, and ensure
actions have a clear label and operable touch target. The island is capped at
440 dp on wide desktop windows and adapts to available safe width on narrow
screens.

### Durable in-app notifications use the shared notification system

For new producers, use `StroomFeedback.notify` or an existing feature-facing
`NotificationService` method for notices intended for the inbox. In-app inbox
retention depends on the in-app notification setting. Use
`NotificationFlowOverlay` for the shared presentation of persisted notices. The shared overlay supplies the configured
notification island, its ball state, expansion, and action presentation. Do not
build a feature-specific banner, island, floating ball, or second notification
queue. `IslandFeedback` remains the API for brief local feedback and does not
create a durable notification.

Add a typed event source and result type, then emit through a feature-facing
service method with a stable target and a unique event ID for each operation.
For example, app updates use `NotificationSource.appUpdate` and
`NotificationService().updateReady(attemptId: attemptId, version: version)` or
`updateFailed(attemptId: attemptId, version: version, error: error)` for a
network failure, or `updateVerificationFailed(...)` when package validation
fails. The
attempt ID prevents a late result from a superseded operation from being
announced; one stable app-update target lets a newer terminal result replace
the older inbox item. Validate the target again when routing an action.

App-update messages are in-app only and respect the existing in-app
notification setting even when system notifications are enabled. A background
result is stored without a foreground announcement. When the app resumes, the
shared overlay opens its island first and collapses it to the floating ball
after the normal three-second dwell. Cancellation is not a terminal failure
and must not create an event. Persisted app-update events keep a stable target
across cold starts; ready events restore and validate their saved package,
while failed events restore safe localized retry state. A new attempt removes
the older event. Actions open the existing update dialog for explicit install
or retry; they do not install automatically. Keep source-specific copy
localized while leaving placement, animation, and interaction to the shared
overlay.

### Portable feedback producers

For new producers, use the public [`StroomFeedback` integration guide](feedback.md) for brief status and durable notice events. Keep brief local status transient; route inbox-worthy results through the facade or an established feature-facing service method and the shared overlay. The facade does not let feature code create notification surfaces or bypass source-specific target/action validation.

### Formal notification flow

Formal task notifications use a separate in-app flow and local inbox. Grouping
is presentation-only: distinct successful events remain distinct inbox records
and can still be read separately. Keep the island visible for its 3-second
dwell, preserve the remaining dwell when the app is hidden or the surface is
temporarily covered, and respect reduced-motion settings. Failures interrupt
routine success feedback so an error is not hidden behind confirmations.

Keep the local formal history bounded to 100 records and let users read one or
all records. Retain typed event identity when grouping or retrying, and avoid
creating duplicate records for the same event. A persistent ball becomes idle
after 5 seconds and softens its shell background and shadow over 220 ms; this
idle treatment does not change notification dwell or history.

For long-running work, show typed progress only after 2 seconds and only when
the source surface is no longer active. Limit progress updates to 5 per second
and update the existing event in place instead of adding a stream of duplicate
history entries. Reduced motion applies to notification entrance, flight, and
idle transitions.

#### Floating notification ball avoidance

The persistent notification ball uses measured, currently visible page controls
as avoidance obstacles. Wrap relevant fixed controls in
`NotificationAvoidanceObstacle`; its registry ignores inactive routes, offstage
content, and disabled tickers and removes entries when controls leave the tree.
Keep obstacles scoped to controls that can overlap the ball, such as a chat
composer, page floating action button, or bottom navigation. Placement respects
safe areas and keyboard insets, selects the nearest free vertical interval on
the saved side, and changes sides only when that side has no free interval. The
saved side and proportional vertical position remain the user's explicit
placement preference; temporary avoidance does not persist a new one.

#### Responsive modal bottom-origin panels

Apply these Stroom width rules only to modal bottom sheets (panels that originate from the bottom).

- When the available viewport width is at least `600 dp`, constrain the panel width to `min(640 dp, availableWidth - 48 dp)` and keep at least `24 dp` between each panel edge and the viewport edge. Do not stretch a bottom-origin panel edge-to-edge on these wide viewports.
- Bound these bottom-origin panels to `min(80% of the available viewport, 640 dp)` in height. Keep long content scrollable within that bound and respect system safe areas.
- Use a `28 dp` corner radius and `16 dp` content inset. Use theme-aware `surfaceContainerHigh` or `surface` roles, with a clear title and close or cancel action.
- Preserve the panel's expected selection, cancel, outside-tap, and back behavior, and expose selected state semantically.

- Keep overlays anchored to the action or selection they belong to and inside the visible viewport, including short windows and keyboard-open states.
- Preserve expected outside-tap, back, escape, and selection dismissal behavior. Don't dismiss a destructive confirmation merely because a child control was tapped.
- Destructive actions use `error` semantics and are separated from routine actions when both share a menu. State the consequence in a confirmation dialog when the action is hard to reverse.
- Dialogs and sheets should have bounded content, a clear title, and an obvious close/cancel path. Test the narrowest supported layout and text expansion.
- The suggestion overlay in [`lib/pages/llm_model_config_shared.dart`](../lib/pages/llm_model_config_shared.dart) is a menu-like overlay; the overlay in [`lib/widgets/drag_sort_area.dart`](../lib/widgets/drag_sort_area.dart) is drag feedback and is not a menu.

## 6. Chat and rendered content

### Chat and composer

Chat page code is split across [`lib/pages/chat_page.dart`](../lib/pages/chat_page.dart) and adjacent `chat_page_*` files. Keep messages, assistant/topic controls, search/history, attachments, and composer actions aligned with their existing component boundaries. Distinguish user and assistant content without relying on color alone. Keep the composer usable with the software keyboard open, preserve draft text across supported navigation, and make send/stop/attachment states explicit. Verify long responses, streaming updates, and narrow layouts.

Chat timeline previews use one static line. On overflow, fade the last 40 logical pixels of a thought at the reading end. Use an ellipsis for tool labels and argument previews. Tools begin collapsed even while running. Expanding a thought or tool hides its preview and reveals the content inline. Live thoughts show the first complete line of the latest paragraph, retaining the previous line while the next one is incomplete. Completed thoughts show the opening line. Strip bold markers from these previews and omit round numbers.

The contextual message sheet shows a static three-line excerpt above grouped actions. Use an ellipsis for longer excerpts. Use More to open it. Long press text or drag with a mouse to select directly. Select text opens the full message in a scrollable sheet. Copy selections from the original source, including complete formula delimiters and formatted runs. Tap a formula for a larger view.

The conversation toolbar is an intentional exception to the compact-label marquee rule. Reading the conversation takes priority over continuous title motion. Keep the title centered on one static line with an ellipsis. Tap, click, or keyboard activation opens the full title and rename action. Desktop hover also reveals it. Sidebar topics and other bounded labels retain the shared measured reveal behavior.

### First-party Markdown

[ChatMarkdown](../lib/pages/chat/render/chat_markdown.dart) renders replies, reasoning and the selection sheet with the dsh-Go Markdown and formula components. Tables and scientific diagrams have separate zoom and source controls. Keep unclosed display math readable as source during streaming. Reuse the local [science renderer](../lib/widgets/science/science_renderer.dart) for diagrams and preserve access to the source when rendering is unavailable.

Stroom's in-repository [`streaming_markdown` package](../packages/streaming_markdown/README.md) renders Markdown in text preview. Its block and inline renderer sources include [headings](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/leaf/heading.dart), [paragraphs](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/leaf/paragraph.dart), [lists](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/container/list.dart), [quotes](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/container/blockquote.dart), [code blocks](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/leaf/code_block.dart), [tables](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/container/table.dart), [links](../packages/streaming_markdown/markdown_widget/lib/widget/blocks/leaf/link.dart), and [images](../packages/streaming_markdown/markdown_widget/lib/widget/inlines/img.dart).

Keep heading hierarchy legible, paragraphs and lists separated, quote/code/table blocks distinct from surrounding text, and links visibly interactive. Long code and wide tables must remain usable on narrow screens without forcing the whole page beyond its bounds. Images should preserve aspect ratio and have useful failure/placeholder behavior. Streaming updates should not cause avoidable jumps that lose the reader's position. This coverage includes Stroom's first-party Markdown renderer only; the external math component's rendering and source are explicitly excluded.

## 7. Feature-family guidance

These links are orientation points in the current source tree, not a claim that a single file owns the entire feature. Search the full `lib/` tree for additional shared widgets and call sites before editing.

| Feature family | Current examples | Consistency checks |
|---|---|---|
| Home and app shell | [`home_page_navigation.dart`](../lib/pages/home_page_navigation.dart), `home_page_home_content.dart` | Responsive navigation, module cards, page-level actions, empty/recent states. |
| Chat, assistants, topics, search, history | [`chat_page.dart`](../lib/pages/chat_page.dart), `topic_selection_page.dart`, `conversations_page.dart`, `assistant_selection_page.dart` | Message/composer states, search/filter, selection, topic/history menus, long/streaming content. |
| Files, text, media, gallery, editor, viewers | [`file_manager_view.dart`](../lib/widgets/file_manager_view.dart), `text_storage_page.dart`, `video_gallery_page.dart`, `markdown_extensions.dart` | Grid/list parity, file type accents, selection, preview/editor errors, media overlays. |
| OCR | [`ocr_page.dart`](../lib/pages/ocr_page.dart), `ocr_model_config_page.dart` | Unconfigured and configured providers, model selection, validation, result/error states. |
| ASR and recording | [`asr_page.dart`](../lib/pages/asr_page.dart), `asr_model_config_page.dart` | File/recording selection, scrollable localized empty guidance, progress/cancel, model settings, permissions and errors. |
| TTS and voice editing | [`tts_create_page.dart`](../lib/pages/tts_create_page.dart), `voice_batch_add_page.dart` | Voice/model selection, preview/playback, batch progress, dense controls. |
| Audio separation and playback | [`audio_separation_page.dart`](../lib/pages/audio_separation_page.dart), `audio_separation_shared.dart` | Floating selection controls, waveform/player contrast, progress and output actions. |
| Task list and Task Flow | [`unified_task_list_page.dart`](../lib/pages/unified_task_list_page.dart), [`task_flow_list_page.dart`](../lib/task_flow/pages/task_flow_list_page.dart), [`block_editor_dialog.dart`](../lib/task_flow/widgets/block_editor_dialog.dart) | Status/category accents, hierarchy of flow cards, editor validation, run states. |
| Providers, models, MCP | [`provider_config_page.dart`](../lib/pages/provider_config_page.dart), [`model_config_page.dart`](../lib/pages/model_config_page.dart), [`mcp_server_config_page.dart`](../lib/pages/mcp_server_config_page.dart) | Form/help/field patterns, dropdown consistency, test/connection and validation states. |
| Settings, backup, notifications, logs | [`settings_page.dart`](../lib/pages/settings_page.dart), [`notification_settings_page.dart`](../lib/pages/notification_settings_page.dart), [`backup_restore_page.dart`](../lib/pages/backup_restore_page.dart), [`log_viewer_page.dart`](../lib/pages/log_viewer_page.dart) | Section headings, grouped settings, destructive/restore confirmation, dense log readability. |
| Anki | [`anki_page.dart`](../lib/pages/anki_page.dart) | Review-card surface, queue/empty/loading states, answer and navigation actions. |
| CatCatch | [`catcatch_page.dart`](../lib/pages/catcatch_page.dart), [`catcatch_policy_menu.dart`](../lib/task_flow/widgets/catcatch_policy_menu.dart) | Capture/permission states, policy choices, category semantics and progress. |
| Browser, downloads, cookies | [`browser_page.dart`](../lib/pages/browser_page.dart), [`browser_cookies_page.dart`](../lib/pages/browser_cookies_page.dart), [`download_manager.dart`](../lib/catcatch/engine/download_manager.dart), [`browser_cookie_service.dart`](../lib/services/browser_cookie_service.dart) | Navigation/toolbar density, download progress, permission and cookie settings. |
| Mermaid and charts | [`mermaid_chart_page.dart`](../lib/pages/mermaid_chart_page.dart), [`mermaid_render_widget.dart`](../lib/widgets/mermaid_render_widget.dart) | Editor/preview split, code density, render errors, viewport fit and mode selection. |

### Representative captured screens

These contact sheets show selected real screens from the current Flutter Web build; they are examples, not a complete screen inventory. Each panel is an actual Flutter-rendered app screenshot placed beside its caption, with no generated or redrawn UI. Captures used Flutter 3.47.9 / Dart 3.13.7, Microsoft Edge 142, a 430 × 932 viewport, and zh-CN. The isolated browser profile had no restored account data. OCR, ASR, and TTS providers were unconfigured, and no provider request or API call was made. The settings sheet includes light and dark appearance examples; the other examples are light theme.

| Examples | Captured screens |
|---|---|
| Browser script deletion/trust and cookie-clear confirmations at 320 × 320 logical pixels, de-DE, light theme, and 2× text scale. Production dialogs keep the confirmation action visible while their localized body scrolls; each screenshot pair shows the start and scrolled end. The safe fixture does not delete scripts, import scripts, clear cookies, or make network requests. | ![Browser script deletion confirmation at the start](ui-constrained-text-qa/vertical-browser-dialog-body/browser-script-delete-de-DE-320x320-scale2-light.png) [Scrolled end](ui-constrained-text-qa/vertical-browser-dialog-body/browser-script-delete-de-DE-320x320-scale2-light-scrolled.png); ![Browser script trust warning at the start](ui-constrained-text-qa/vertical-browser-dialog-body/browser-script-trust-de-DE-320x320-scale2-light.png) [Scrolled end](ui-constrained-text-qa/vertical-browser-dialog-body/browser-script-trust-de-DE-320x320-scale2-light-scrolled.png); ![Cookie-clear confirmation at the start](ui-constrained-text-qa/vertical-browser-dialog-body/browser-clear-cookies-de-DE-320x320-scale2-light.png) [Scrolled end](ui-constrained-text-qa/vertical-browser-dialog-body/browser-clear-cookies-de-DE-320x320-scale2-light-scrolled.png) |
| Home, assistant selection, empty file state, and a local sample text file list. | ![Home, assistant selection, and file browser examples](images/ui-guidelines/core-navigation.png) |
| Unconfigured OCR, the OCR image-quality popup, unconfigured ASR, and unconfigured TTS. | ![Recognition and speech examples](images/ui-guidelines/recognition-speech.png) |
| OCR instruction management at 320 × 640 logical pixels, en-US, light theme, and 1× text scale. A safe in-memory unnamed instruction shows its complete first-line label in the production management dialog; no input has focus, the software keyboard is closed, and no request or persistence occurs. | ![OCR instruction manager with a long unnamed label](ui-constrained-text-qa/vertical-ocr-unnamed-label/ocr-unnamed-label-en-320x640-scale1-light.png) [Play the clipped label reveal preview](ui-constrained-text-qa/vertical-ocr-unnamed-label/ocr-unnamed-label-motion-preview.webm) |
| Empty Task Flow, its built-in template sheet, and empty audio-separation and web-download states. The task list is not pictured because the isolated fresh web profile could not restore its task history. | ![Task Flow and media examples](images/ui-guidelines/tasks-media.png) |
| CatCatch resource kind badges at 320 × 640 logical pixels, fr-FR, light theme, and 1× text scale. A safe in-memory fixture shows segment, playlist, and full-video resources with the playlist selected; no control is focused, the keyboard is closed, and no network request is made. | ![CatCatch resource badges in a narrow French layout](ui-constrained-text-qa/catcatch-resource-badge/resource-kind-badges-fr-320x640-scale1-light.png) [Play the clipped badge reveal preview](ui-constrained-text-qa/catcatch-resource-badge/resource-kind-badge-motion-pt-200x640-scale1.webm) |
| Task Flow block card header at 320 × 640 logical pixels, pt-BR, light theme, and 1× text scale. A safe in-memory flow shows the localized audio-separation title and its temporary-output, settings, replace, and menu controls; no input is focused, the software keyboard is closed, and no task or provider request is started. | ![Task Flow block card header in a narrow Portuguese layout](ui-constrained-text-qa/vertical-flow-card-header/flow-block-card-pt-BR-320x640-scale1-light.png) |
| Task Flow block parameter details at 320 × 640 logical pixels, en-US, light theme, and 1× text scale. A safe local fixture shows an unknown long parameter key and its readable value; no input is focused and the software keyboard is closed. | ![Task Flow parameter details in a narrow layout](ui-constrained-text-qa/task-flow-parameter-dialog/parameter-dialog-en-320x640-scale1-light.png) |
| In-app audio text picker metadata at 320 × 640 and 1200 × 800 logical pixels, de-DE, light theme, and 1× text scale. A safe in-memory record shows the complete character count and file size wrapping in the narrow picker and fitting on one line in the wide picker. No control is focused and the software keyboard is closed. | ![Narrow audio text picker metadata](ui-constrained-text-qa/vertical-audio-picker-metadata/audio-picker-metadata-narrow-de-DE-320x640-scale1-light.png) [Wide audio text picker metadata](ui-constrained-text-qa/vertical-audio-picker-metadata/audio-picker-metadata-wide-de-DE-scale1-light.png) |
| Settings overview, light and dark appearance, and a new OCR provider editor. The editor is unsaved; no provider request was made. | ![Settings and unsaved provider editor examples](images/ui-guidelines/settings-providers.png) |
| Provider settings ASR dialog at 320 × 640 logical pixels, en-US, light theme, and 1× text scale. A safe fixture shows an unsaved ASR provider on its parameter tab; no input is focused, the software keyboard is closed, and no account data or provider request is used. Roboto and Material Icons are loaded from the Flutter SDK for legible widget capture. | ![Provider ASR settings dialog in a narrow layout](images/ui-constrained-text-qa/provider-settings-row/provider-settings-asr-en-320x640-scale1-light.png) |
| Provider configuration header at 320 × 640 logical pixels, fr-FR, light theme, and 1× text scale. A safe in-memory LLM provider shows the localized configuration heading and add action; no control is focused, the software keyboard is closed, and no account data or provider request is used. | ![Provider configuration header in a narrow French layout](ui-constrained-text-qa/vertical-provider-config-header/provider-config-header-fr-320x640-scale1-light.png) |
| MCP provider and built-in badges at 320 × 640 logical pixels, de-DE, light theme, and 1× text scale. A safe in-memory fixture shows the long provider title, vendor badge, integration type, a custom MCP card, and built-in tool cards; no control is focused, the software keyboard is closed, and no provider request or persistence occurs. A 1000 × 640 companion shows the original inline row when labels fit. | ![German provider badges in a narrow layout](images/ui-constrained-text-qa/vertical-provider-badges/provider-badges-de-320x640-scale1-light.png) [1.8× text scale](images/ui-constrained-text-qa/vertical-provider-badges/provider-badges-de-320x640-scale1_8-light.png) [1000 × 640 inline layout](images/ui-constrained-text-qa/vertical-provider-badges/provider-badges-de-1000x640-scale1-light.png) [Play the clipped title reveal preview](images/ui-constrained-text-qa/vertical-provider-badges/provider-badge-motion-preview.webm) |
| Provider custom parameters at 320 × 640 logical pixels, fr-FR, light theme, and 1× text scale. A safe in-memory provider shows its custom parameter heading, add action, and parameter editor; no control has focus, the software keyboard is closed, and no provider request is made. | ![Provider custom parameter editor in a narrow French layout](ui-constrained-text-qa/vertical-provider-custom-params/provider-custom-params-fr-320x640-scale1-light.png) |
| Local sample text list, its actual file popup menu, blank new-text editor, and first-party Markdown preview. | ![Text files and first-party Markdown preview examples](images/ui-guidelines/files-markdown.png) |
| Message Search at 320 × 640 logical pixels, zh_CN, light theme, and 1× text scale; includes a clipped highlighted snippet and a fitting highlighted snippet. | ![Message Search clipped and fitting highlighted snippet results](images/ui-guidelines/search-highlight-reveal/search-highlight-reveal-320x640.png) [Play the vertical reveal preview](images/ui-guidelines/search-highlight-reveal/search-highlight-reveal-motion.webm) |
| Chat composer edit capsule at 320 × 640 logical pixels, fr-FR, light theme, and 1× text scale. This is a safe local fixture with no focused input, software keyboard, account data, or network request. The motion preview uses 2× text scale to show the clipped label reveal. | ![Chat composer edit capsule in a narrow French locale layout](images/ui-guidelines/edit-mode-capsule/capsule-320x640.png) [Play the clipped-label motion preview](images/ui-guidelines/edit-mode-capsule/capsule-motion-preview.webm) |
| Production chat file preview chip at 320 × 640, en-US, Material 3, with fitting scale 1× and the exact two-line `annual.pdf` filename at 3×. The old 72 dp surface left 56 dp after padding for an 86 dp label; the fixed surface grows to show both lines. A long in-memory filename demonstrates vertical reveal, endpoint pause, return, and offscreen/reduced-motion handling. No account data, persistence, or file operation is used. | [Before fix](ui-constrained-text-qa/chat-file-chip/chat-file-chip-two-line-before-fix-320x640-scale3-light.png) [Fitting light](ui-constrained-text-qa/chat-file-chip/chat-file-chip-fitting-320x640-scale1-light.png) [Fitting dark](ui-constrained-text-qa/chat-file-chip/chat-file-chip-fitting-320x640-scale1-dark.png) [Two-line scale 3×](ui-constrained-text-qa/chat-file-chip/chat-file-chip-two-line-320x640-scale3-light.png) [Long-name start](ui-constrained-text-qa/chat-file-chip/chat-file-chip-long-name-start-320x640-scale3-light.png) [Play the vertical reveal preview](ui-constrained-text-qa/chat-file-chip/chat-file-chip-vertical-reveal.webm) |
| Fullscreen chat edit dialog at 320 × 640 logical pixels, fr-FR, light theme, and normal 1× text scale, with the focused editor field and no software keyboard. A supplemental 2× capture shows the clipped heading and its reveal. | ![Fullscreen edit dialog at normal text scale in a narrow French locale layout](ui-constrained-text-qa/vertical-chat-edit-dialog/edit-dialog-fr-320x640-scale1-light.png) [2× clipped-heading screenshot](ui-constrained-text-qa/vertical-chat-edit-dialog/edit-dialog-fr-320x640-scale2-light.png) [Play the 2× heading reveal preview](ui-constrained-text-qa/vertical-chat-edit-dialog/edit-dialog-heading-motion.webm) |
| Chat edit warning in the production composer at 320 × 640, fr-FR, light theme, 1× scale, no focus, keyboard closed; and in production ChatPage at 320 × 640, fr-FR, light theme, 1.5× scale, edit field focused, with a 260dp keyboard inset simulated in Flutter Web. Local fixtures use no account or provider/network requests. | ![Chat edit warning wrapping in the production composer](ui-constrained-text-qa/vertical-chat-edit-warning/edit-warning-fr-320x640-scale1-light.png) [ChatPage keyboard-state capture](ui-constrained-text-qa/vertical-chat-edit-warning/chat-page-edit-warning-fr-320x640-scale1.5-keyboard.png) |
| Home media selection at 320 × 640 logical pixels, de-DE, light theme, and 1× text scale. A safe local fixture shows the clipped media type badge with no focused control, software keyboard, account data, or provider request. | ![Home media selection with the localized media type badge](ui-guidelines/images/ui-constrained-text-qa/home-media-badge/media-selection-de-320x640.png) [Play the media badge reveal preview](ui-guidelines/images/ui-constrained-text-qa/home-media-badge/media-badge-motion-preview.webm) |
| Production ASR page empty state at 320 × 560 logical pixels, de-DE, light theme, 2× text scale, and left-to-right direction; the narrow capture is scrolled to its expanded wrapped guidance. A safe local fixture has no focused control, software keyboard, account data, or provider request. The 430 × 932 companion shows the original fitting centered state at 1× scale. | ![Scrollable ASR empty guidance in German at expanded text scale](images/ui-guidelines/asr-empty-state/asr-empty-state-de-DE-320x560-scale2-light.png) [Fitting centered baseline](images/ui-guidelines/asr-empty-state/asr-empty-state-de-DE-430x932-scale1-light.png) |
| JSON value editor at 320 × 640 logical pixels, fr-FR, light theme, and 1× text scale. A safe local fixture shows invalid JSON status wrapping beside Cancel and the disabled Confirm action; the editor has focus and the software keyboard is not displayed. No account data or network request is used. | ![Narrow French JSON value editor with visible validation status and actions](ui-guidelines/images/ui-constrained-text-qa/vertical-json-actions/json-actions-fr-320x640.png) |
| Shared JSON code editor at 320 × 640 logical pixels, de-DE, light theme, and 1× and 2× text scales. A safe local fixture shows multiline source; at 2×, the focused editor naturally wraps a long logical line. The software keyboard is closed; no account data or network request is used. | ![Shared JSON editor with line numbers at 1× text scale](ui-guidelines/images/ui-constrained-text-qa/vertical-editor-gutter-scale/editor-gutter-de-320x640-scale1-light.png) [2× text scale](ui-guidelines/images/ui-constrained-text-qa/vertical-editor-gutter-scale/editor-gutter-de-320x640-scale2-light.png) |
| Anki delete confirmation at 320 × 640 logical pixels, en-US, light theme, and 1× and 2× text scales. A safe in-memory deck name expands the confirmation body; no control has focus, the software keyboard is closed, and no account data or network request is used. | ![Long Anki deck delete confirmation in a narrow layout at normal text scale](ui-constrained-text-qa/vertical-anki-delete-confirm/anki-delete-confirm-en-320x640-scale1-light.png) [2× text scale](ui-constrained-text-qa/vertical-anki-delete-confirm/anki-delete-confirm-en-320x640-scale2-light.png) |
| Backup restore failure at 320 × 640 logical pixels, de-DE, light theme, and 1× text scale. A safe local fixture displays a long fake diagnostic with the partial-restore warning and exit/restart actions; no control has focus, the software keyboard is closed, and no backup or restore runs. | ![Backup restore error diagnostic and actions](ui-constrained-text-qa/vertical-backup-error/restore-error-de-DE-320x640-scale1-light.png) [Scrolled diagnostic and recovery warning](ui-constrained-text-qa/vertical-backup-error/restore-error-details-de-DE-320x640-scale1-light.png) |
| Backup restore result at 320 × 640 logical pixels, de-DE, light theme, and 1× text scale. The production restart-result dialog displays localized skipped-category details and restart guidance from a safe local fixture; the top and scrolled captures keep both actions visible. No control has focus, the software keyboard is closed, and no backup, restore, account data, or network request is used. | ![Backup restore result dialog with the start of its scrollable details](ui-constrained-text-qa/vertical-result-dialog-scroll/restore-result-de-DE-320x640-scale1-light.png) [Scrolled details with restart actions still visible](ui-constrained-text-qa/vertical-result-dialog-scroll/restore-result-de-DE-320x640-scale1-light-scrolled.png) |
| Backup info dialog at 320 × 640 logical pixels, de-DE, light theme, with 1× and 2.5× text scales. The production Anki data explanation fits at 1× and scrolls at 2.5× while the action remains visible; a safe local fixture uses no focused control, software keyboard, backup, restore, persistence, account data, or network request. | ![Anki backup info dialog at normal scale](ui-constrained-text-qa/vertical-backup-info-scroll/backup-info-de-DE-320x640-scale1-light.png) [2.5× text scale](ui-constrained-text-qa/vertical-backup-info-scroll/backup-info-de-DE-320x640-scale2_5-light.png) [Scrolled details with action visible](ui-constrained-text-qa/vertical-backup-info-scroll/backup-info-de-DE-320x640-scale2_5-light-scrolled.png) |
| Batch Rename preview at 320 × 640 logical pixels, German light theme at 1× and English light theme at 1.5× text scale. A safe in-memory filename shows the complete original and proposed names together in the naturally scrolling preview; no control has focus, the software keyboard is closed, and no account data or file operation is used. | ![Batch Rename preview in German at normal text scale](ui-constrained-text-qa/vertical-batch-rename-preview/batch-rename-preview-de-320x640-scale1-light.png) [English at 1.5× text scale](ui-constrained-text-qa/vertical-batch-rename-preview/batch-rename-preview-en-320x640-scale1_5-light.png) |
| Background service controls at 320 × 640 logical pixels, fr-FR, light and dark themes, and 1× text scale. A safe local fixture renders the production service action widget with the service running and no operation in progress. No control has focus, the software keyboard is closed, and the callbacks are no-ops. | ![French background service controls in light theme](ui-constrained-text-qa/vertical-background-service-buttons/service-running-fr-320x640-scale1-light.png) [Dark theme](ui-constrained-text-qa/vertical-background-service-buttons/service-running-fr-320x640-scale1-dark.png) [Play the stop label reveal preview](ui-constrained-text-qa/vertical-background-service-buttons/service-stop-label-reveal-fr-320x640.webm) |

## 8. Accessibility, localization, and platform behavior

- Label icon buttons and custom controls for screen readers; preserve logical focus order and announce validation, progress, selection, and result changes.
- Keep keyboard navigation, visible focus, activation keys, back/escape behavior, and focus return when a dialog or menu closes. Don't trap keyboard focus in a popup.
- Support text scaling without clipped controls or hidden actions. Allow localized labels to wrap and scroll rather than truncating important actions. Use generated localization resources instead of adding UI strings in only one locale.
- Meet adequate text and control contrast in light and dark themes, including disabled states and content over images. Pair color with text, icon, shape, or position for status meaning.
- Respect safe areas and platform conventions for keyboard, navigation, dialogs, window resizing, and pointer/hover interaction. A mobile-only interaction is not sufficient when a feature is available on desktop/web.

## 9. Contributor workflow and review checklist

Before changing a UI pattern:

1. Search `lib/` and `packages/streaming_markdown/` for the widget, theme role, text, radius/spacing pattern, and all call sites. Search tests only to understand existing coverage; don't mistake test fixtures for production UI.
2. Identify the shared component or theme owner. Reuse it when it fits; if a shared component must change, inspect every caller and preserve legitimate per-feature differences.
3. Update all affected screens, not only the first matching call site. Keep feature accents, compact dense controls, media overlays, and purposeful capsule shapes when their role warrants an exception.
4. Check light and dark themes, the relevant narrow/wide or portrait/landscape state, long/localized text, and keyboard/overlay behavior for the affected feature.
5. Validate changed code with the repository's relevant checks. For visual changes, add a genuine representative screenshot and state description to the pull request when practical; never use unrelated fixtures as screen captures.
6. Keep external math component ownership out of changes. Update this guide or the popup/dropdown inventory when a shared convention or call-site census changes.

For each UI pull request, record impacted screens/components, the shared-widget and call-site search performed, validation, and the representative light/dark or layout state checked. Use the checklist in [`.github/pull_request_template.md`](../.github/pull_request_template.md).
