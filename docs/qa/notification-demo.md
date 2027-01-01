# Notification lab

In a debug build, open **Settings → Notifications → Developer feedback lab** (开发者通知演示). Profile and release builds omit the entry.

1. Tap the floating ball. Check the two transcription tasks at 34% and 78%, then collapse the panel. Drag the ball to the opposite edge.
2. Choose an icon, message, action count and delivery size. **Show feedback** uses the shared transient island. Retry updates the current sample and Undo dismisses it. Warning is a transient severity. **Send receipt** uses a failure for Failure and a completion for the other kinds, including the custom motion.
3. Send three receipts. Tap the island during entry, or wait for the flight and tap the ball. Verify the panel shows the selected number of text actions alongside the read control. Retry adds a synthetic task. Open task shows its local ID below the task controls. Mark one or all receipts read.
4. **Finish next task** removes the oldest task and sends one receipt. Watch the ring switch to the next task. Finish the last task and restore the pair.
5. Combine dark, narrow and large text previews. Scroll to reach all controls. Reset or leave while feedback is visible, then reopen and check the initial two tasks and empty inbox.

The lab uses a dedicated navigator and provider container. Samples never go through the system notification service, task storage, read archive or saved ball position. The preview uses a namespaced motion renderer that holds no session data.
