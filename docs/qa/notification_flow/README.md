# In-app notification flow QA

The screenshots in this folder render the production overlay with two sample
task results, including a retry and an open-result action, in light and dark Material 3 themes. The fixtures stay in the
widget test and never enter the persisted inbox.

Regenerate the eight screenshots with:

```sh
flutter test --no-pub tests/widgets/notification_flow_capture_test.dart
```

The regular flow tests cover the three second island dwell, ball arrival,
dragging the island to the ball, pausing while the app is hidden, opening and
reading banner rows, new arrivals while the banner is open, the isolated
settings preview, and a narrow two-times text scale.
