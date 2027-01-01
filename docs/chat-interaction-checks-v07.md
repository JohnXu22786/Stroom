# Chat interaction checks for v0.7

This note records the automated UI evidence for the message page interaction paths covered by the chat checks unit. Tests render the Flutter widgets in the repository's `flutter_test` environment.

## Coverage and evidence

| Interaction | Regression coverage | Evidence |
| --- | --- | --- |
| Bundled message renderer on each CI platform | Mounts the actual bundled message document, then uses targeted search matches to scroll to the beginning and end of an 80-paragraph response | `integration_test/message_view_smoke_test.dart`: “long-response top/bottom navigation passed”; run by the Linux, Web, Android, iOS simulator, macOS, and Windows message-platform CI jobs |
| Long conversation scrolling | Initial positioning of a long assistant response; keyboard and focus behavior while the message list is scrolled away from the tail | `tests/pages/chat_page/chat_page_initial_scroll_test.dart`; `tests/pages/chat_page/chat_page_keyboard_scroll_test.dart` |
| Focus and viewport resize | A focused composer retains its draft and remains inside the viewport after resizing from 400×600 to 360×420 logical pixels in a 90-message conversation | `chat_page_keyboard_scroll_test.dart`: “focused composer keeps its draft visible after a compact viewport resize in a long conversation” |
| File selection | The app file picker selects an image, opens the editor, and returns edited bytes when confirmed; composer handoff delivers selected bytes to send | `tests/pages/chat/composer/app_file_picker_dialog_test.dart`: “the quick editor processes in place, then the selection holds the edited bytes”; `tests/pages/chat/composer/chat_composer_widget_test.dart`: “selected bytes reach send and a cancelled pick leaves no attachment” |
| Picker cancellation | System back at the picker root closes the picker and returns `null`; a cancelled platform picker handoff leaves no attachment | `tests/pages/chat/composer/app_file_picker_dialog_test.dart`: “system back at the root closes the picker with null”; `chat_composer_widget_test.dart`: “selected bytes reach send and a cancelled pick leaves no attachment” |
| Image preview navigation | Tapping an image attachment on `ChatPage` opens the full-screen preview; system back closes it and restores the message view | `tests/pages/chat_page/chat_page_attachment_only_bubble_test.dart`: “opening an image attachment and using system back returns to chat” |
| Web preview navigation | HTML and Mermaid previews exit while preserving the composer draft and active document snapshot | `tests/pages/chat_page/chat_page_web_preview_state_test.dart` |

## Limits

- These are rendered Flutter widget tests, not emulator/device runs. Keyboard insets and viewport dimensions are driven by the test binding, so platform IME animation timing and OS-specific resize behavior are not exercised.
- The app picker and editor use deterministic widget fixtures. The composer handoff test mocks the file-picker method channel, so it checks selection and cancellation outcomes without opening an OS chooser.
- The integration smoke mounts the real bundled message document and verifies targeted search navigation to matches at both ends of a long response. It does not automate a platform keyboard or the composer; keyboard/draft, file picker, and full-screen preview interactions are covered by the named Flutter widget tests above.
- The ChatPage attachment-navigation test uses a missing image path to exercise the preview's loading/error state and the back-navigation path. Successful image decoding is covered separately by `tests/pages/chat/dialogs/image_preview_dialog_test.dart`.
- No browser renderer or physical device was used for this unit.
