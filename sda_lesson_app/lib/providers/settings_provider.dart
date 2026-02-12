import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// ✅ 1. KEEP SCREEN ON PROVIDER
// (Controls the toggle state. In a real app, you'd listen to this 
// and call 'WakelockPlus.enable()' or 'disable()')
final keepScreenOnProvider = StateProvider<bool>((ref) => false);

// ✅ 2. DAILY REMINDER PROVIDERS
// Controls if the reminder is active
final reminderEnabledProvider = StateProvider<bool>((ref) => false);

// Controls the time chosen (defaults to 8:00 AM)
final reminderTimeProvider = StateProvider<TimeOfDay>((ref) {
  return const TimeOfDay(hour: 8, minute: 0);
});