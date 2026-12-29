import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _temporaryConversationDurationKey =
    'temporary_conversation_duration_minutes';

/// Retention choices supported by temporary conversations, in minutes.
const List<int> kTemporaryConversationDurationOptions = [5, 15, 30, 60, 1440];

/// Default temporary conversation retention is one hour.
const int kDefaultTemporaryConversationDurationMinutes = 60;

/// Reads the saved duration before temporary conversation expiry is calculated.
/// Invalid or missing values use the one-hour default.
Future<Duration> loadTemporaryConversationDuration() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    final minutes = preferences.getInt(_temporaryConversationDurationKey);
    return Duration(
      minutes: kTemporaryConversationDurationOptions.contains(minutes)
          ? minutes!
          : kDefaultTemporaryConversationDurationMinutes,
    );
  } catch (error) {
    debugPrint('Failed to load temporary conversation duration: $error');
    return const Duration(
      minutes: kDefaultTemporaryConversationDurationMinutes,
    );
  }
}

final temporaryConversationDurationProvider =
    StateNotifierProvider<TemporaryConversationDurationNotifier, Duration>((
      ref,
    ) {
      final notifier = TemporaryConversationDurationNotifier();
      notifier.load();
      return notifier;
    });

class TemporaryConversationDurationNotifier extends StateNotifier<Duration> {
  TemporaryConversationDurationNotifier()
    : super(
        const Duration(minutes: kDefaultTemporaryConversationDurationMinutes),
      );

  bool _userModified = false;

  Future<void> load() async {
    final duration = await loadTemporaryConversationDuration();
    if (!_userModified) state = duration;
  }

  Future<void> setDuration(Duration duration) async {
    final minutes = duration.inMinutes;
    if (!kTemporaryConversationDurationOptions.contains(minutes) ||
        duration != Duration(minutes: minutes)) {
      return;
    }
    _userModified = true;
    state = Duration(minutes: minutes);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt(_temporaryConversationDurationKey, minutes);
    } catch (error) {
      debugPrint('Failed to save temporary conversation duration: $error');
    }
  }
}
