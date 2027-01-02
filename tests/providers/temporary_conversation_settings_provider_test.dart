// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/temporary_conversation_settings_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'loads saved retention and defaults for missing or invalid values',
    () async {
      expect(
        await loadTemporaryConversationDuration(),
        const Duration(hours: 1),
      );

      SharedPreferences.setMockInitialValues({
        'temporary_conversation_duration_minutes': 15,
      });
      expect(
        await loadTemporaryConversationDuration(),
        const Duration(minutes: 15),
      );

      SharedPreferences.setMockInitialValues({
        'temporary_conversation_duration_minutes': 999,
      });
      expect(
        await loadTemporaryConversationDuration(),
        const Duration(hours: 1),
      );
    },
  );

  test(
    'persists supported selections and ignores unsupported durations',
    () async {
      final notifier = TemporaryConversationDurationNotifier();
      await notifier.setDuration(const Duration(minutes: 30));
      await notifier.setDuration(const Duration(minutes: 10));

      expect(
        await loadTemporaryConversationDuration(),
        const Duration(minutes: 30),
      );
    },
  );
}
