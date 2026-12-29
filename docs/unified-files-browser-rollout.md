# Unified files browser

`FilesPage` now opens directly into `UnifiedFilesBrowserPage` for both the
standalone `/files` route and the Files destination in the Home shell. The old
four-page tab container and its duplicate entry button are removed. Text,
image, video, and audio files open through the existing typed editors and
players from the browser's preview and Open action.

The browser owns the ordinary `files` directory tree, filters, search,
selection, copy/move, import/export, rename, delete, preferences, and its one
`listenForLibraryRefresh` subscription. New offers folder creation and generic
file import alongside typed text, TTS, audio recording/import, image
capture/import, video recording/import, and text import actions. Item menus
keep the common file operations and add the relevant typed tools, including
image editing/OCR and audio regeneration when source text is available.
Video thumbnails retain the persisted list/grid toggle and show probed duration
badges where the platform can read duration metadata. Audio preview offers a
compact play/pause bar with seek, close, and full-player entry; it disposes on
page hide, file replacement, or full-player navigation.

The Home shell continues to pass page visibility to pause watchers while the
Files page is hidden. Its existing reset and parent-navigation signals act on
the unified browser, and entering Files refreshes the current directory while
preserving the selected folder. Typed media routes refresh the browser when
they return.

Legacy tab ordering remains a migration input for the browser's category
filters. Saved unified preferences take precedence; no legacy file page stays
mounted or listens in the background after cutover.
