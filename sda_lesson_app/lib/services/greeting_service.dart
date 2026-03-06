import 'package:shared_preferences/shared_preferences.dart';

class GreetingService {
  static const String _keyLastSeenNewYear = 'last_seen_new_year_2026';
  static const int _sabbathStartHour = 18;
  static const int _sabbathStartMinute = 30;
  static const int _sabbathEndHour = 18;
  static const int _sabbathEndMinute = 40;

  /// Checks if we should show the New Year 2026 Card
  static Future<bool> shouldShowNewYearCard() async {
    final now = DateTime.now();

    // 1. Check Date Range (Jan 1, 2026 to Jan 20, 2026)
    final startDate = DateTime(2026, 1, 1);
    final endDate = DateTime(2026, 1, 20, 23, 59, 59);

    if (now.isBefore(startDate) || now.isAfter(endDate)) {
      return false;
    }

    // 2. Check 3-Hour Cooldown
    final prefs = await SharedPreferences.getInstance();
    final lastSeenMillis = prefs.getInt(_keyLastSeenNewYear);

    if (lastSeenMillis != null) {
      final lastSeenTime = DateTime.fromMillisecondsSinceEpoch(lastSeenMillis);
      final difference = now.difference(lastSeenTime);

      // If seen less than 3 hours ago, DO NOT show
      if (difference.inHours < 3) {
        return false;
      }
    }

    // If we pass checks, we allow showing it.
    // NOTE: We update the timestamp only when the widget is actually built/shown.
    return true;
  }

  /// Call this when the New Year card is actually rendered to reset the 3-hour timer
  static Future<void> markNewYearCardAsSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _keyLastSeenNewYear,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  static DateTime _recentFriday(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final int daysSinceFriday = (now.weekday - DateTime.friday + 7) % 7;
    return today.subtract(Duration(days: daysSinceFriday));
  }

  static DateTime sabbathStart(DateTime now) {
    final friday = _recentFriday(now);
    return DateTime(
      friday.year,
      friday.month,
      friday.day,
      _sabbathStartHour,
      _sabbathStartMinute,
    );
  }

  static DateTime sabbathEnd(DateTime now) {
    final start = sabbathStart(now);
    return DateTime(
      start.year,
      start.month,
      start.day + 1,
      _sabbathEndHour,
      _sabbathEndMinute,
    );
  }

  /// Checks if current time is within Sabbath window:
  /// Friday 18:30 -> Saturday 18:40
  static bool isSabbathTime() {
    final now = DateTime.now();
    final start = sabbathStart(now);
    final end = sabbathEnd(now);
    final bool afterStart = now.isAtSameMomentAs(start) || now.isAfter(start);
    final bool beforeEnd = now.isBefore(end);
    return afterStart && beforeEnd;
  }
}
