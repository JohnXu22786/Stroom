# Task Flow media selection

![A Task Flow waiting for media selection](flow-media-selection-en-280x640-1x-light.png)

This capture shows the production Task Flow card while it waits for the user to
choose a media resource. The flow summary appears once, its selection controls
sit directly below it, and the details link follows the action. Internal step
history and saved checkpoints are available from Details.
The selection action stays readable at the narrow viewport, and Details lists
per-file child outcomes, including cancelled items that have no saved output.

Capture state: English (`en_US`), Material 3 light theme. The image is rendered
from the production widgets by `tests/pages/unified_task_list/task_list_v3_capture_test.dart`;
the test loads Roboto, Material Icons, and a readable CJK font before capture.

The full record view and per-file inspection sheet use a 1.6 text scale at a
280 px viewport. Each surface has English and Chinese captures in light and
dark themes:

- Flow details: [`English light`](flow-details-en-280x640.png),
  [`English dark`](flow-details-en-dark-280x640.png),
  [`中文浅色`](flow-details-zh-light-280x640.png),
  [`中文深色`](flow-details-zh-dark-280x640.png).
- File details: [`English light`](flow-file-details-en-280x640.png),
  [`English dark`](flow-file-details-en-dark-280x640.png),
  [`中文浅色`](flow-file-details-zh-light-280x640.png),
  [`中文深色`](flow-file-details-zh-dark-280x640.png).
