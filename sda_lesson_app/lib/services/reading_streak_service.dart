import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart';

import '../providers/app_refresh_providers.dart';
import 'sync_service.dart';
import 'streak_achievements_service.dart';

class ReadingStreakDay {
  final DateTime date;
  final String label;
  final bool isRead;
  final bool isToday;

  const ReadingStreakDay({
    required this.date,
    required this.label,
    required this.isRead,
    required this.isToday,
  });
}

class ReadingStreakEntry {
  final String id;
  final String dateKey;
  final String source;
  final String resourceId;
  final String title;
  final String subtitle;
  final String coverImage;
  final DateTime lastReadAt;
  final Map<String, dynamic> payload;

  const ReadingStreakEntry({
    required this.id,
    required this.dateKey,
    required this.source,
    required this.resourceId,
    required this.title,
    required this.subtitle,
    required this.coverImage,
    required this.lastReadAt,
    required this.payload,
  });

  factory ReadingStreakEntry.fromJson(Map<String, dynamic> json) {
    final payloadRaw = json['payload'];
    return ReadingStreakEntry(
      id: (json['id'] ?? '').toString(),
      dateKey: (json['dateKey'] ?? '').toString(),
      source: (json['source'] ?? 'reader').toString(),
      resourceId: (json['resourceId'] ?? '').toString(),
      title: (json['title'] ?? 'Study resource').toString(),
      subtitle: (json['subtitle'] ?? '').toString(),
      coverImage: (json['coverImage'] ?? '').toString(),
      lastReadAt:
          DateTime.tryParse((json['lastReadAt'] ?? '').toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      payload: payloadRaw is Map
          ? Map<String, dynamic>.from(payloadRaw)
          : const <String, dynamic>{},
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'dateKey': dateKey,
      'source': source,
      'resourceId': resourceId,
      'title': title,
      'subtitle': subtitle,
      'coverImage': coverImage,
      'lastReadAt': lastReadAt.toIso8601String(),
      'payload': payload,
    };
  }
}

class ReadingStreakSnapshot {
  final int currentStreak;
  final int weekReadCount;
  final int totalReadDays;
  final List<ReadingStreakDay> week;

  const ReadingStreakSnapshot({
    required this.currentStreak,
    required this.weekReadCount,
    required this.totalReadDays,
    required this.week,
  });
}

class ReadingStreakWeekSummary {
  final DateTime start;
  final DateTime end;
  final int readDays;
  final int resourceCount;
  final List<ReadingStreakDay> days;

  const ReadingStreakWeekSummary({
    required this.start,
    required this.end,
    required this.readDays,
    required this.resourceCount,
    required this.days,
  });
}

class ReadingStreakService {
  static const String _boxName = 'reading_streaks';
  static const String _datesKey = 'read_dates';
  static const String _entriesKey = 'read_entries';
  static const String _lastReadAtKey = 'last_read_at';
  static const String _lastSourceKey = 'last_read_source';
  static const Duration _cloudSyncThrottle = Duration(seconds: 45);
  static final DateFormat _dayFormat = DateFormat('yyyy-MM-dd');
  static final DateFormat _labelFormat = DateFormat('E');
  static DateTime? _lastCloudSyncQueuedAt;

  static void recordReadInBackground({
    String source = 'reader',
    String? resourceId,
    String? title,
    String subtitle = '',
    String coverImage = '',
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) {
    unawaited(
      markRead(
            source: source,
            resourceId: resourceId,
            title: title,
            subtitle: subtitle,
            coverImage: coverImage,
            payload: payload,
          )
          .then((_) {
            ReadingActivityBus.notifyChanged();
          })
          .catchError((Object e) {
            debugPrint('[ReadingStreakService] Could not record read: $e');
          }),
    );
  }

  static Future<ReadingStreakSnapshot> markRead({
    DateTime? now,
    String source = 'reader',
    String? resourceId,
    String? title,
    String subtitle = '',
    String coverImage = '',
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) async {
    final box = await Hive.openBox(_boxName);
    final dates = _readDateSet(box);
    final readAt = now ?? DateTime.now();
    final dateKey = _dayKey(readAt);
    dates.add(dateKey);
    await box.put(_datesKey, _trimDates(dates).toList());
    await _upsertEntry(
      box,
      dateKey: dateKey,
      source: source,
      resourceId: resourceId,
      title: title,
      subtitle: subtitle,
      coverImage: coverImage,
      payload: payload,
      readAt: readAt,
    );
    await box.put(_lastReadAtKey, readAt.toIso8601String());
    await box.put(_lastSourceKey, source);
    _queueCloudSync();
    final snapshot = await getSnapshot(now: now);
    unawaited(_checkAchievements(snapshot, source: source));
    return snapshot;
  }

  static Future<void> _checkAchievements(
    ReadingStreakSnapshot snapshot, {
    String? source,
  }) async {
    final newlyUnlocked = await StreakAchievementService.checkAndUnlock(
      snapshot: snapshot,
      firstReadSource: source,
    );
    if (newlyUnlocked.isNotEmpty) {
      ReadingActivityBus.notifyAchievements(newlyUnlocked);
      unawaited(SyncService.syncAchievementsNow());
    }
  }

  static void _queueCloudSync() {
    final now = DateTime.now();
    final lastQueued = _lastCloudSyncQueuedAt;
    if (lastQueued != null && now.difference(lastQueued) < _cloudSyncThrottle) {
      return;
    }
    _lastCloudSyncQueuedAt = now;
    unawaited(SyncService.syncReadingStreakNow());
  }

  static Future<ReadingStreakSnapshot> getSnapshot({DateTime? now}) async {
    final box = await Hive.openBox(_boxName);
    final entries = _readEntries(box);
    final dates = _readDateSet(box)..addAll(_dateKeysFromEntries(entries));
    final today = _dateOnly(now ?? DateTime.now());
    final weekStart = _weekStart(today);
    final week = List<ReadingStreakDay>.generate(7, (index) {
      final date = weekStart.add(Duration(days: index));
      final key = _dayKey(date);
      return ReadingStreakDay(
        date: date,
        label: _labelFormat.format(date),
        isRead: dates.contains(key),
        isToday: _dayKey(date) == _dayKey(today),
      );
    });

    return ReadingStreakSnapshot(
      currentStreak: _currentStreak(dates, today),
      weekReadCount: week.where((day) => day.isRead).length,
      totalReadDays: dates.length,
      week: week,
    );
  }

  static Future<List<ReadingStreakEntry>> entriesForDay(DateTime date) async {
    final box = await Hive.openBox(_boxName);
    final dateKey = _dayKey(date);
    final dates = _readDateSet(box);
    final entries = _readEntries(
      box,
    ).where((entry) => _entryMatchesDate(entry, dateKey)).toList();
    entries.sort((a, b) => b.lastReadAt.compareTo(a.lastReadAt));
    if (entries.isEmpty && dates.contains(dateKey)) {
      return [_legacyDateMarkerEntry(date)];
    }
    return entries;
  }

  static Future<List<ReadingStreakEntry>> entriesForWeek(
    DateTime weekStart,
  ) async {
    final box = await Hive.openBox(_boxName);
    final start = _weekStart(_dateOnly(weekStart));
    final weekKeys = List<String>.generate(
      7,
      (index) => _dayKey(start.add(Duration(days: index))),
    ).toSet();
    final entries = _readEntries(
      box,
    ).where((entry) => _entryMatchesAnyDate(entry, weekKeys)).toList();
    entries.sort((a, b) => b.lastReadAt.compareTo(a.lastReadAt));
    return entries;
  }

  static Future<List<ReadingStreakWeekSummary>> weekSummaries({
    DateTime? now,
    int weeks = 12,
  }) async {
    final box = await Hive.openBox(_boxName);
    final entries = _readEntries(box);
    final dates = _readDateSet(box)..addAll(_dateKeysFromEntries(entries));
    final today = _dateOnly(now ?? DateTime.now());
    final currentWeekStart = _weekStart(today);
    final count = weeks.clamp(1, 54).toInt();

    return List<ReadingStreakWeekSummary>.generate(count, (weekIndex) {
      final start = currentWeekStart.subtract(Duration(days: weekIndex * 7));
      final weekKeys = <String>{};
      final days = List<ReadingStreakDay>.generate(7, (dayIndex) {
        final date = start.add(Duration(days: dayIndex));
        final key = _dayKey(date);
        weekKeys.add(key);
        return ReadingStreakDay(
          date: date,
          label: _labelFormat.format(date),
          isRead: dates.contains(key),
          isToday: _dayKey(date) == _dayKey(today),
        );
      });

      return ReadingStreakWeekSummary(
        start: start,
        end: start.add(const Duration(days: 6)),
        readDays: days.where((day) => day.isRead).length,
        resourceCount: entries
            .where((entry) => _entryMatchesAnyDate(entry, weekKeys))
            .length,
        days: days,
      );
    });
  }

  static DateTime weekStartFor(DateTime date) {
    return _weekStart(_dateOnly(date));
  }

  static Future<void> _upsertEntry(
    Box box, {
    required String dateKey,
    required String source,
    required String? resourceId,
    required String? title,
    required String subtitle,
    required String coverImage,
    required Map<String, dynamic> payload,
    required DateTime readAt,
  }) async {
    final cleanResourceId = (resourceId ?? source).trim().isEmpty
        ? source
        : (resourceId ?? source).trim();
    final entryId = '$dateKey|$source|$cleanResourceId';
    final entries = _readEntries(box);
    final nextEntry = ReadingStreakEntry(
      id: entryId,
      dateKey: dateKey,
      source: source,
      resourceId: cleanResourceId,
      title: (title ?? '').trim().isEmpty
          ? _sourceLabel(source)
          : title!.trim(),
      subtitle: subtitle.trim(),
      coverImage: coverImage.trim(),
      lastReadAt: readAt,
      payload: payload,
    );

    final index = entries.indexWhere((entry) => entry.id == entryId);
    if (index == -1) {
      entries.add(nextEntry);
    } else {
      entries.removeAt(index);
      entries.add(nextEntry);
    }

    final keptDateKeys = _trimDates(
      entries.map((entry) => entry.dateKey).toSet(),
    ).toSet();
    final normalized = entries
        .where((entry) => keptDateKeys.contains(entry.dateKey))
        .toList();
    await box.put(
      _entriesKey,
      normalized.map((entry) => entry.toJson()).toList(),
    );
  }

  static Set<String> _readDateSet(Box box) {
    final raw = box.get(_datesKey);
    if (raw is List) {
      return raw
          .map((value) => value.toString())
          .where((value) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value))
          .toSet();
    }
    return <String>{};
  }

  static List<ReadingStreakEntry> _readEntries(Box box) {
    final raw = box.get(_entriesKey);
    if (raw is! List) return <ReadingStreakEntry>[];
    return raw
        .whereType<Map>()
        .map(
          (item) =>
              ReadingStreakEntry.fromJson(Map<String, dynamic>.from(item)),
        )
        .where((entry) => entry.dateKey.isNotEmpty && entry.title.isNotEmpty)
        .toList();
  }

  static Iterable<String> _trimDates(Set<String> dates) {
    final sorted = dates.toList()..sort();
    if (sorted.length <= 370) return sorted;
    return sorted.sublist(sorted.length - 370);
  }

  static Set<String> _dateKeysFromEntries(List<ReadingStreakEntry> entries) {
    return entries
        .where((entry) => entry.lastReadAt.millisecondsSinceEpoch > 0)
        .map((entry) => _dayKey(entry.lastReadAt))
        .toSet();
  }

  static bool _entryMatchesDate(ReadingStreakEntry entry, String dateKey) {
    if (entry.dateKey == dateKey) return true;
    if (entry.lastReadAt.millisecondsSinceEpoch <= 0) return false;
    return _dayKey(entry.lastReadAt) == dateKey;
  }

  static bool _entryMatchesAnyDate(
    ReadingStreakEntry entry,
    Set<String> dateKeys,
  ) {
    if (dateKeys.contains(entry.dateKey)) return true;
    if (entry.lastReadAt.millisecondsSinceEpoch <= 0) return false;
    return dateKeys.contains(_dayKey(entry.lastReadAt));
  }

  static ReadingStreakEntry _legacyDateMarkerEntry(DateTime date) {
    final dateKey = _dayKey(date);
    return ReadingStreakEntry(
      id: '$dateKey|study_session|legacy',
      dateKey: dateKey,
      source: 'study_session',
      resourceId: dateKey,
      title: 'Study session',
      subtitle:
          'This day was recorded before resource-level streak details were available.',
      coverImage: '',
      lastReadAt: _dateOnly(date),
      payload: const <String, dynamic>{},
    );
  }

  static int _currentStreak(Set<String> dates, DateTime today) {
    if (dates.isEmpty) return 0;
    var cursor = today;
    if (!dates.contains(_dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }

    var count = 0;
    while (dates.contains(_dayKey(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  static DateTime _dateOnly(DateTime value) {
    return DateTime(value.year, value.month, value.day);
  }

  static DateTime _weekStart(DateTime today) {
    return today.subtract(Duration(days: today.weekday % 7));
  }

  static String _dayKey(DateTime value) {
    return _dayFormat.format(_dateOnly(value));
  }

  static String _sourceLabel(String source) {
    switch (source) {
      case 'lesson':
        return 'Lesson';
      case 'alive_in_jesus':
        return 'Alive in Jesus';
      case 'bible':
        return 'Bible';
      case 'egw':
        return 'EGW Book';
      case 'devotional':
        return 'Devotional';
      case 'mission':
        return 'Mission Quarterly';
      default:
        return 'Study resource';
    }
  }
}
