import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ✅ 1. KEEP SCREEN ON PROVIDER
// (Controls the toggle state. In a real app, you'd listen to this
// and call 'WakelockPlus.enable()' or 'disable()')
final keepScreenOnProvider = StateProvider<bool>((ref) => false);

class ReminderEnabledNotifier extends StateNotifier<bool> {
  ReminderEnabledNotifier() : super(false) {
    _load();
  }

  static const _enabledKey = 'reminder_enabled';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(_enabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
  }
}

class ReminderTimeNotifier extends StateNotifier<TimeOfDay> {
  ReminderTimeNotifier() : super(const TimeOfDay(hour: 8, minute: 0)) {
    _load();
  }

  static const _hourKey = 'reminder_hour';
  static const _minuteKey = 'reminder_minute';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final hour = prefs.getInt(_hourKey);
    final minute = prefs.getInt(_minuteKey);
    if (hour != null && minute != null) {
      state = TimeOfDay(hour: hour, minute: minute);
    }
  }

  Future<void> setTime(TimeOfDay time) async {
    state = time;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_hourKey, time.hour);
    await prefs.setInt(_minuteKey, time.minute);
  }
}

// ✅ 2. DAILY REMINDER PROVIDERS
final reminderEnabledProvider =
    StateNotifierProvider<ReminderEnabledNotifier, bool>((ref) {
      return ReminderEnabledNotifier();
    });

final reminderTimeProvider =
    StateNotifierProvider<ReminderTimeNotifier, TimeOfDay>((ref) {
      return ReminderTimeNotifier();
    });

final reminderSettingsLoadedProvider = FutureProvider<bool>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final enabled = prefs.getBool(ReminderEnabledNotifier._enabledKey);
  final hour = prefs.getInt(ReminderTimeNotifier._hourKey);
  final minute = prefs.getInt(ReminderTimeNotifier._minuteKey);
  return enabled != null || (hour != null && minute != null);
});
