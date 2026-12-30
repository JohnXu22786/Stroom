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

The full record view is captured at
[`flow-details-en-280x640.png`](flow-details-en-280x640.png).
The per-file inspection sheet, opened from the saved file row, is captured at
[`flow-file-details-en-280x640.png`](flow-file-details-en-280x640.png).
Both detail captures use a 1.6 text scale at a 280 px viewport to check
wrapping and scrolling with larger text.
