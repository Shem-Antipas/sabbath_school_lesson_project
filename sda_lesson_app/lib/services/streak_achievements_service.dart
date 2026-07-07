import 'dart:async';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'reading_streak_service.dart';

class StreakBadgeColors {
  final Color primary;
  final Color dark;
  final Color light;

  const StreakBadgeColors({
    required this.primary,
    required this.dark,
    required this.light,
  });

  static const blue = StreakBadgeColors(
    primary: Color(0xFF1565C0),
    dark: Color(0xFF0D47A1),
    light: Color(0xFFBBDEFB),
  );
  static const orange = StreakBadgeColors(
    primary: Color(0xFFEF6C00),
    dark: Color(0xFFE65100),
    light: Color(0xFFFFE0B2),
  );
  static const gold = StreakBadgeColors(
    primary: Color(0xFFF9A825),
    dark: Color(0xFFF57F17),
    light: Color(0xFFFFF9C4),
  );
  static const red = StreakBadgeColors(
    primary: Color(0xFFD32F2F),
    dark: Color(0xFFB71C1C),
    light: Color(0xFFFFCDD2),
  );
}

class StreakAchievement {
  final String id;
  final String title;
  final String description;
  final String iconAsset;
  final int requiredStreak;
  final int requiredTotalDays;
  final StreakBadgeColors badgeColors;

  const StreakAchievement({
    required this.id,
    required this.title,
    required this.description,
    this.iconAsset = '🔥',
    this.requiredStreak = 0,
    this.requiredTotalDays = 0,
    this.badgeColors = StreakBadgeColors.blue,
  });

  bool isUnlocked(ReadingStreakSnapshot snapshot) =>
      snapshot.currentStreak >= requiredStreak &&
      snapshot.totalReadDays >= requiredTotalDays;
}

class StreakAchievementService {
  static const String _boxName = 'streak_achievements';
  static const String _unlockedKey = 'unlocked_ids';
  static const String _lastNotifiedIdKey = 'last_notified_id';

  static const List<StreakAchievement> achievements = [
    StreakAchievement(
      id: 'first_read',
      title: 'First Step',
      description: 'Read your first lesson',
      requiredStreak: 0,
      requiredTotalDays: 1,
      badgeColors: StreakBadgeColors.blue,
    ),
    StreakAchievement(
      id: 'week_streak',
      title: 'Full Week',
      description: '7-day reading streak',
      iconAsset: '📅',
      requiredStreak: 7,
      requiredTotalDays: 7,
      badgeColors: StreakBadgeColors.orange,
    ),
    StreakAchievement(
      id: 'two_week_streak',
      title: 'Disciplined',
      description: '14-day reading streak',
      iconAsset: '💪',
      requiredStreak: 14,
      requiredTotalDays: 14,
      badgeColors: StreakBadgeColors.orange,
    ),
    StreakAchievement(
      id: 'month_streak',
      title: 'Committed',
      description: '30-day reading streak',
      iconAsset: '🏆',
      requiredStreak: 30,
      requiredTotalDays: 30,
      badgeColors: StreakBadgeColors.gold,
    ),
    StreakAchievement(
      id: 'quarter_streak',
      title: 'Quarter Champion',
      description: '90-day reading streak — a full quarter!',
      iconAsset: '👑',
      requiredStreak: 90,
      requiredTotalDays: 90,
      badgeColors: StreakBadgeColors.red,
    ),
    StreakAchievement(
      id: 'ten_total',
      title: 'Explorer',
      description: 'Read on 10 different days',
      requiredTotalDays: 10,
      badgeColors: StreakBadgeColors.orange,
    ),
    StreakAchievement(
      id: 'fifty_total',
      title: 'Dedicated',
      description: 'Read on 50 different days',
      iconAsset: '⭐',
      requiredTotalDays: 50,
      badgeColors: StreakBadgeColors.gold,
    ),
    StreakAchievement(
      id: 'hundred_total',
      title: 'Scholar',
      description: 'Read on 100 different days',
      iconAsset: '📚',
      requiredTotalDays: 100,
      badgeColors: StreakBadgeColors.gold,
    ),
    StreakAchievement(
      id: 'year_total',
      title: 'Year-Round Reader',
      description: 'Read on 365 different days',
      iconAsset: '🎉',
      requiredTotalDays: 365,
      badgeColors: StreakBadgeColors.red,
    ),
  ];

  static Future<Set<String>> unlockedIds() async {
    final box = await Hive.openBox(_boxName);
    final raw = box.get(_unlockedKey);
    if (raw is List) return raw.map((e) => e.toString()).toSet();
    return <String>{};
  }

  static Future<List<StreakAchievement>> checkAndUnlock({
    required ReadingStreakSnapshot snapshot,
    String? firstReadSource,
  }) async {
    final unlocked = await unlockedIds();
    final newlyUnlocked = <StreakAchievement>[];

    for (final achievement in achievements) {
      if (unlocked.contains(achievement.id)) continue;
      if (achievement.isUnlocked(snapshot)) {
        unlocked.add(achievement.id);
        if (achievement.id == 'first_read' && firstReadSource != null) {
          final sourceLabel = _sourceLabel(firstReadSource);
          newlyUnlocked.add(StreakAchievement(
            id: achievement.id,
            title: achievement.title,
            description: 'Read your first $sourceLabel',
            iconAsset: achievement.iconAsset,
            badgeColors: achievement.badgeColors,
          ));
        } else {
          newlyUnlocked.add(achievement);
        }
      }
    }

    if (newlyUnlocked.isNotEmpty) {
      final box = await Hive.openBox(_boxName);
      await box.put(_unlockedKey, unlocked.toList());
    }

    return newlyUnlocked;
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'lesson':
        return 'Sabbath School lesson';
      case 'bible':
        return 'Bible chapter';
      case 'egw':
        return 'EGW book';
      case 'devotional':
        return 'devotional';
      case 'mission':
        return 'Mission Quarterly story';
      case 'alive_in_jesus':
        return 'Alive in Jesus lesson';
      default:
        return 'study resource';
    }
  }

  static Future<void> dismissNotification(String id) async {
    final box = await Hive.openBox(_boxName);
    await box.put(_lastNotifiedIdKey, id);
  }

  static Future<String?> lastNotifiedId() async {
    final box = await Hive.openBox(_boxName);
    return box.get(_lastNotifiedIdKey) as String?;
  }

  static List<StreakAchievement> locked(List<StreakAchievement> all) {
    return all.where((a) => !all.contains(a)).toList();
  }
}
