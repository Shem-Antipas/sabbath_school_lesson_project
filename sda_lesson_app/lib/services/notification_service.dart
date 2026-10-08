import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

import '../models/lesson_content.dart';
import '../models/lesson.dart';
import '../models/quarterly.dart';
import 'api_service.dart';
import 'notification_history_service.dart';
import 'reading_streak_service.dart';

@pragma('vm:entry-point')
void notificationTapBackground(fln.NotificationResponse response) {
  debugPrint(
    "Notification background response: payload=${response.payload}, "
    "action=${response.actionId}",
  );
}

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final fln.FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      fln.FlutterLocalNotificationsPlugin();
  final StreamController<String?> _notificationTapController =
      StreamController<String?>.broadcast();
  String _resolvedTzName = 'UTC';
  static const int dailyReminderId = 0;
  static const int sabbathReminderId = 1;
  static const int streakNudgeId = 2;
  static const int lapseNudgeId = 3;
  static const int dailyReminderBaseId = 1000;
  static const int dailyReminderWindowDays = 21;
  static const String _openLessonPayloadPrefix = 'open_lesson|';
  static const String _openBiblePayloadPrefix = 'open_bible_verse|';
  static const String _notificationSmallIcon = 'ic_notification';
  static const Duration _dailyLessonLookupTimeout = Duration(seconds: 20);
  static const String _dailyReminderChannelId = 'daily_study_reminders_v3';
  static const String _sabbathReminderChannelId = 'sabbath_start_reminders_v3';
  static const String _inAppChannelId = 'in_app_notifications_v1';
  static const Color _notificationAccentColor = Color(0xFF083B7A);

  Stream<String?> get notificationTapStream =>
      _notificationTapController.stream;

  static const List<fln.AndroidNotificationAction> _androidActions =
      <fln.AndroidNotificationAction>[
        fln.AndroidNotificationAction(
          'read_now',
          'Read Now',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        fln.AndroidNotificationAction(
          'open_app',
          'Open App',
          showsUserInterface: true,
          cancelNotification: true,
        ),
      ];

  String? _payloadFromResponse(fln.NotificationResponse response) {
    if (response.actionId == 'read_now') {
      final payload = response.payload;
      if (payload != null && payload.isNotEmpty) return payload;
      return 'open_today_lesson';
    }
    if (response.actionId == 'open_app') {
      return 'open_app';
    }
    final payload = response.payload;
    if (payload != null && payload.isNotEmpty) {
      return payload;
    }
    return 'open_today_lesson';
  }

  static String buildLessonPayload({
    required String lessonIndex,
    required String lessonTitle,
  }) {
    final encodedTitle = Uri.encodeComponent(lessonTitle);
    return '$_openLessonPayloadPrefix$lessonIndex|$encodedTitle';
  }

  static ({String lessonIndex, String lessonTitle})? parseLessonPayload(
    String? payload,
  ) {
    if (payload == null || !payload.startsWith(_openLessonPayloadPrefix)) {
      return null;
    }
    final raw = payload.substring(_openLessonPayloadPrefix.length);
    final parts = raw.split('|');
    if (parts.isEmpty || parts.first.trim().isEmpty) return null;
    final lessonIndex = parts.first.trim();
    final title = parts.length > 1
        ? Uri.decodeComponent(parts.sublist(1).join('|')).trim()
        : "Today's Lesson";
    return (
      lessonIndex: lessonIndex,
      lessonTitle: title.isEmpty ? "Today's Lesson" : title,
    );
  }

  static String buildBiblePayload(String reference) {
    return '$_openBiblePayloadPrefix${Uri.encodeComponent(reference)}';
  }

  static String? parseBiblePayload(String? payload) {
    if (payload == null || !payload.startsWith(_openBiblePayloadPrefix)) {
      return null;
    }
    final raw = payload.substring(_openBiblePayloadPrefix.length).trim();
    if (raw.isEmpty) return null;
    return Uri.decodeComponent(raw);
  }

  Future<void> init() async {
    await _configureLocalTimezone();

    const fln.AndroidInitializationSettings initializationSettingsAndroid =
        fln.AndroidInitializationSettings(_notificationSmallIcon);

    const fln.DarwinInitializationSettings initializationSettingsDarwin =
        fln.DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        );

    const fln.InitializationSettings initializationSettings =
        fln.InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsDarwin,
        );

    await flutterLocalNotificationsPlugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (fln.NotificationResponse response) {
        final resolvedPayload = _payloadFromResponse(response);
        debugPrint(
          "Notification tapped: payload=${response.payload}, action=${response.actionId}, resolved=$resolvedPayload",
        );
        _notificationTapController.add(resolvedPayload);
      },
      onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
    );

    await _createAndroidReminderChannels();

    final launchDetails = await flutterLocalNotificationsPlugin
        .getNotificationAppLaunchDetails();
    if ((launchDetails?.didNotificationLaunchApp ?? false) &&
        launchDetails?.notificationResponse != null) {
      final payload = _payloadFromResponse(
        launchDetails!.notificationResponse!,
      );
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        _notificationTapController.add(payload);
      });
    }
  }

  Future<void> _createAndroidReminderChannels() async {
    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImplementation == null) return;

    await _deleteStaleAndroidReminderChannels(androidImplementation);

    await androidImplementation.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        description: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );
    await androidImplementation.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _sabbathReminderChannelId,
        'Sabbath Reminders',
        description: 'Sabbath start reminder with Bible verse',
        importance: fln.Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );
    await androidImplementation.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _inAppChannelId,
        'App Notifications',
        description: 'In-app notifications and alerts',
        importance: fln.Importance.high,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );
  }

  Future<void> _deleteStaleAndroidReminderChannels(
    fln.AndroidFlutterLocalNotificationsPlugin androidImplementation,
  ) async {
    const staleChannelIds = <String>[
      'daily_study_reminders',
      'daily_study_reminders_v1',
      'daily_study_reminders_v2',
      'sabbath_start_reminders',
      'sabbath_start_reminders_v1',
      'sabbath_start_reminders_v2',
    ];

    for (final channelId in staleChannelIds) {
      try {
        await androidImplementation.deleteNotificationChannel(
          channelId: channelId,
        );
      } catch (e) {
        debugPrint(
          "Could not delete stale notification channel $channelId: $e",
        );
      }
    }
  }

  Future<void> _configureLocalTimezone() async {
    tz.initializeTimeZones();

    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final candidates = <String>{};

    void addOffsetCandidates(String raw) {
      final normalized = raw.replaceAll(' ', '');
      final match = RegExp(
        r'(?:UTC|GMT)?([+-])(\d{1,2})(?::?(\d{2}))?$',
        caseSensitive: false,
      ).firstMatch(normalized);
      if (match == null) return;
      final sign = match.group(1)!;
      final hour = int.tryParse(match.group(2) ?? '');
      final minute = int.tryParse(match.group(3) ?? '0') ?? 0;
      if (hour == null) return;

      if (minute == 0) {
        final etcSign = sign == '+' ? '-' : '+';
        candidates.add('Etc/GMT$etcSign$hour');
      }

      if (sign == '+' && hour == 3 && minute == 0) {
        candidates.add('Africa/Nairobi');
      }
      if (sign == '+' && hour == 2 && minute == 0) {
        candidates.add('Africa/Cairo');
      }
      if (sign == '+' && hour == 1 && minute == 0) {
        candidates.add('Europe/Berlin');
      }
      if (sign == '-' && hour == 5 && minute == 0) {
        candidates.add('America/New_York');
      }
      if (sign == '-' && hour == 6 && minute == 0) {
        candidates.add('America/Chicago');
      }
      if (sign == '-' && hour == 8 && minute == 0) {
        candidates.add('America/Los_Angeles');
      }
    }

    try {
      final timezoneInfo = await FlutterTimezone.getLocalTimezone();
      final identifier = timezoneInfo.identifier.trim();
      final localizedName = timezoneInfo.localizedName?.name.trim();
      if (identifier.isNotEmpty) {
        candidates.add(identifier);
        candidates.add(identifier.replaceAll(' ', '_'));
        addOffsetCandidates(identifier);
      }
      if (localizedName != null && localizedName.isNotEmpty) {
        candidates.add(localizedName);
        candidates.add(localizedName.replaceAll(' ', '_'));
        addOffsetCandidates(localizedName);
      }
    } catch (e) {
      debugPrint("Could not get plugin timezone name: $e");
    }

    final deviceTzName = now.timeZoneName.trim();
    if (deviceTzName.isNotEmpty) {
      candidates.add(deviceTzName);
      candidates.add(deviceTzName.replaceAll(' ', '_'));
      addOffsetCandidates(deviceTzName);
    }

    final tzAbbrevMap = <String, String>{
      'EAT': 'Africa/Nairobi',
      'UTC': 'UTC',
      'GMT': 'Etc/UTC',
      'CET': 'Europe/Berlin',
      'EET': 'Europe/Athens',
      'EST': 'America/New_York',
      'CST': 'America/Chicago',
      'MST': 'America/Denver',
      'PST': 'America/Los_Angeles',
    };
    final mappedByAbbrev = tzAbbrevMap[deviceTzName.toUpperCase()];
    if (mappedByAbbrev != null) {
      candidates.add(mappedByAbbrev);
    }

    final int offsetHours = offset.inMinutes ~/ 60;
    if (offsetHours == 0) {
      candidates.add('Etc/UTC');
      candidates.add('UTC');
    } else {
      final sign = offsetHours >= 0 ? '-' : '+';
      candidates.add('Etc/GMT$sign${offsetHours.abs()}');
    }

    tz.Location? resolved;
    for (final name in candidates) {
      try {
        resolved = tz.getLocation(name);
        _resolvedTzName = name;
        break;
      } catch (_) {}
    }

    if (resolved == null) {
      resolved = tz.getLocation('UTC');
      _resolvedTzName = 'UTC';
    }

    tz.setLocalLocation(resolved);
    debugPrint(
      'Notification timezone resolved: $_resolvedTzName, '
      'deviceNow=$now, tzNow=${tz.TZDateTime.now(tz.local)}',
    );
  }

  Future<bool> requestPermissions() async {
    bool androidGranted = true;
    bool iosGranted = true;

    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidImplementation != null) {
      final enabled = await androidImplementation.areNotificationsEnabled();
      if (enabled == true) {
        androidGranted = true;
      } else {
        final requested = await androidImplementation
            .requestNotificationsPermission();
        androidGranted = requested ?? false;
      }

      try {
        final canExact =
            await androidImplementation.canScheduleExactNotifications() ?? true;
        if (!canExact) {
          await androidImplementation.requestExactAlarmsPermission();
        }
      } catch (e) {
        debugPrint("Exact alarm permission check failed: $e");
      }
    }

    final iosImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.IOSFlutterLocalNotificationsPlugin
        >();

    if (iosImplementation != null) {
      iosGranted =
          await iosImplementation.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }

    return androidGranted && iosGranted;
  }

  Future<bool> requestNotificationPermissionOnly() async {
    bool androidGranted = true;
    bool iosGranted = true;

    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidImplementation != null) {
      final enabled = await androidImplementation.areNotificationsEnabled();
      androidGranted =
          enabled == true ||
          (await androidImplementation.requestNotificationsPermission() ??
              false);

      try {
        final canExact =
            await androidImplementation.canScheduleExactNotifications() ?? true;
        if (!canExact) {
          await androidImplementation.requestExactAlarmsPermission();
        }
      } catch (e) {
        debugPrint("Exact alarm permission request failed: $e");
      }
    }

    final iosImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.IOSFlutterLocalNotificationsPlugin
        >();

    if (iosImplementation != null) {
      iosGranted =
          await iosImplementation.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }

    return androidGranted && iosGranted;
  }

  Future<bool> areNotificationsAllowed() async {
    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidImplementation != null) {
      try {
        return await androidImplementation.areNotificationsEnabled() ?? false;
      } catch (e) {
        debugPrint("Notification permission status check failed: $e");
        return false;
      }
    }

    return true;
  }

  Future<void> resyncAllRemindersIfNotificationsAllowed() async {
    final allowed = await areNotificationsAllowed();
    if (!allowed) {
      debugPrint(
        'Notifications are disabled at OS level. Reminders cannot display.',
      );
      return;
    }

    await resyncSabbathReminderFromStorage();
    await resyncReminderFromStorage();

    if (isSabbathHoursNow()) {
      await cancelNotification(streakNudgeId);
      await cancelNotification(lapseNudgeId);
    } else {
      await scheduleStreakNudge();
      await scheduleLapseNotification();
    }

    await debugDumpPendingReminders();
  }

  Future<void> scheduleDailyNotification({
    required int id,
    required String title,
    required String body,
    required TimeOfDay time,
    String payload = 'open_today_lesson',
    bool allowNearPastTrigger = false,
    bool repeatDaily = false,
  }) async {
    final scheduledDate = _nextInstanceOfTime(
      time,
      allowNearPastTrigger: allowNearPastTrigger,
    );
    final fln.DateTimeComponents? matchComponents = repeatDaily
        ? fln.DateTimeComponents.time
        : null;
    const notificationDetails = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        playSound: true,
        enableVibration: true,
        visibility: fln.NotificationVisibility.public,
        category: fln.AndroidNotificationCategory.reminder,
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
        colorized: true,
        actions: _androidActions,
      ),
      iOS: fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();
    bool useExact = true;
    if (androidImplementation != null) {
      try {
        useExact =
            await androidImplementation.canScheduleExactNotifications() ?? true;
      } catch (e) {
        debugPrint("Exact alarm capability check failed: $e");
      }
    }

    await flutterLocalNotificationsPlugin.cancel(id: id);

    final fln.AndroidScheduleMode primaryScheduleMode = useExact
        ? fln.AndroidScheduleMode.exactAllowWhileIdle
        : fln.AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        payload: payload,
        androidScheduleMode: primaryScheduleMode,
        matchDateTimeComponents: matchComponents,
      );
    } catch (e) {
      debugPrint('Primary reminder scheduling failed, retrying inexact: $e');
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        payload: payload,
        androidScheduleMode: fln.AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: matchComponents,
      );
    }

    await debugDumpPendingReminders();

    try {
      await NotificationHistoryService.addPendingScheduled(
        id: id.toString(),
        title: title,
        body: body,
        payload: payload,
        scheduledFor: scheduledDate,
      );
    } catch (e) {
      debugPrint("Failed to record pending scheduled notification: $e");
    }

    debugPrint(
      "Scheduled daily notification for ${time.hour}:${time.minute}. "
      "Next: $scheduledDate (exact=$useExact, mode=$primaryScheduleMode, tz=$_resolvedTzName)",
    );
  }

  Future<bool> isDailyReminderScheduled() async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    return pending.any(
      (request) =>
          request.id == dailyReminderId ||
          (request.id >= dailyReminderBaseId &&
              request.id < dailyReminderBaseId + dailyReminderWindowDays),
    );
  }

  Future<void> cancelDailyLessonReminderQueue() async {
    await flutterLocalNotificationsPlugin.cancel(id: dailyReminderId);
    await NotificationHistoryService.cancelPending(dailyReminderId.toString());
    for (int i = 0; i < dailyReminderWindowDays; i++) {
      await flutterLocalNotificationsPlugin.cancel(id: dailyReminderBaseId + i);
      await NotificationHistoryService.cancelPending(
        (dailyReminderBaseId + i).toString(),
      );
    }
  }

  Future<void> scheduleDailyLessonReminderQueue({
    required TimeOfDay time,
    bool allowNearPastTrigger = false,
    String language = 'en',
  }) async {
    await cancelDailyLessonReminderQueue();

    final now = tz.TZDateTime.now(tz.local);
    final today = DateTime(now.year, now.month, now.day);
    final lang = language.trim() == 'sw' ? 'sw' : 'en';
    var scheduledCount = 0;

    final api = ApiService();
    final lessonsByQuarterly = await _buildLessonIndexForWindow(
      api: api,
      language: lang,
    );

    await _prefetchAndCacheAllWindowContent(
      api: api,
      language: lang,
      lessonsByQuarterly: lessonsByQuarterly,
    );

    for (var i = 0; i < dailyReminderWindowDays; i++) {
      final targetDate = today.add(Duration(days: i));
      var scheduledAt = tz.TZDateTime(
        tz.local,
        targetDate.year,
        targetDate.month,
        targetDate.day,
        time.hour,
        time.minute,
      );

      if (scheduledAt.isBefore(now)) {
        if (i == 0 &&
            allowNearPastTrigger &&
            now.difference(scheduledAt).inMinutes < 10) {
          scheduledAt = now.add(const Duration(seconds: 20));
        } else {
          continue;
        }
      }

      final reminder = await _resolveDailyLessonReminderForDate(
        api: api,
        targetDate: targetDate,
        language: lang,
        lessonsByQuarterly: lessonsByQuarterly,
      );

      await _scheduleOneShotLessonReminder(
        id: dailyReminderBaseId + i,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload,
        scheduledDate: scheduledAt,
      );
      scheduledCount++;
    }

    debugPrint(
      'Scheduled $scheduledCount day-specific lesson reminders '
      '(window=$dailyReminderWindowDays days).',
    );
    await debugDumpPendingReminders();
  }

  Future<void> _scheduleOneShotLessonReminder({
    required int id,
    required String title,
    required String body,
    required String payload,
    required tz.TZDateTime scheduledDate,
  }) async {
    const notificationDetails = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        playSound: true,
        enableVibration: true,
        visibility: fln.NotificationVisibility.public,
        category: fln.AndroidNotificationCategory.reminder,
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
        colorized: true,
        actions: _androidActions,
      ),
      iOS: fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();
    bool useExact = true;
    if (androidImplementation != null) {
      try {
        useExact =
            await androidImplementation.canScheduleExactNotifications() ?? true;
      } catch (e) {
        debugPrint("Exact alarm capability check failed: $e");
      }
    }

    await flutterLocalNotificationsPlugin.cancel(id: id);

    final scheduleMode = useExact
        ? fln.AndroidScheduleMode.exactAllowWhileIdle
        : fln.AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        payload: payload,
        androidScheduleMode: scheduleMode,
      );
    } catch (e) {
      debugPrint(
        'Lesson reminder scheduling failed for id=$id, retrying inexact: $e',
      );
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        payload: payload,
        androidScheduleMode: fln.AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }

    try {
      await NotificationHistoryService.addPendingScheduled(
        id: id.toString(),
        title: title,
        body: body,
        payload: payload,
        scheduledFor: scheduledDate,
      );
    } catch (e) {
      debugPrint("Failed to record pending scheduled lesson reminder: $e");
    }
  }

  Future<Map<String, _QuarterlyLessons>> _buildLessonIndexForWindow({
    required ApiService api,
    required String language,
  }) async {
    final index = <String, _QuarterlyLessons>{};
    try {
      final quarterlies = await api
          .getQuarterlies(language)
          .timeout(_dailyLessonLookupTimeout);
      final prioritized = _prioritizedDailyLessonQuarterlies(
        quarterlies,
      ).where(_isStandardAdultQuarterly).toList();
      final results = await Future.wait(
        prioritized.map((quarterly) async {
          try {
            final lessons = await api
                .fetchLessons(quarterly.id, language: language)
                .timeout(_dailyLessonLookupTimeout);
            return _QuarterlyLessons(quarterly: quarterly, lessons: lessons);
          } catch (e) {
            debugPrint('Daily reminder skipped quarterly ${quarterly.id}: $e');
            return null;
          }
        }),
      );
      for (final result in results) {
        if (result != null) {
          index[result.quarterly.id] = result;
        }
      }
    } catch (e) {
      debugPrint('Daily reminder quarterlies lookup failed: $e');
    }
    return index;
  }

  Future<void> _prefetchAndCacheAllWindowContent({
    required ApiService api,
    required String language,
    required Map<String, _QuarterlyLessons> lessonsByQuarterly,
  }) async {
    final today = DateTime.now();
    final infos = <_DayResolveInfo>[];

    for (var i = 0; i < dailyReminderWindowDays; i++) {
      final targetDate = today.add(Duration(days: i));
      final cached = await _readCachedDailyLessonReminder(language, targetDate);
      if (cached != null) continue;

      _DatedLessonMatch? match;
      for (final entry in lessonsByQuarterly.values) {
        final lesson = _findLessonForDate(entry.lessons, targetDate);
        if (lesson != null) {
          match = _DatedLessonMatch(quarterly: entry.quarterly, lesson: lesson);
          break;
        }
      }
      if (match == null) {
        // Do not persist a generic fallback. A temporary offline/API failure
        // should be retried on the next reminder resync instead of poisoning
        // this date's cache for the rest of the scheduling window.
        continue;
      }

      infos.add(
        _DayResolveInfo(
          date: targetDate,
          targetReadId: _buildLessonReadId(
            quarterlyId: match.quarterly.id,
            lesson: match.lesson,
            targetDate: targetDate,
            language: language,
          ),
          match: match,
        ),
      );
    }

    if (infos.isEmpty) return;

    final responses = await Future.wait(
      infos.map((info) async {
        try {
          final content = await api
              .fetchLessonContent(info.targetReadId, language: language)
              .timeout(_dailyLessonLookupTimeout);
          return (info: info, content: content);
        } catch (e) {
          debugPrint(
            "Daily reminder day title fetch failed for ${info.date}: $e",
          );
          return (info: info, content: null);
        }
      }),
    );

    for (final r in responses) {
      final content = r.content;
      final dayTitle = _dailyLessonTitleFromContent(content);
      if (dayTitle.isEmpty) {
        // Do not persist a generic fallback. A temporary offline/API failure
        // should be retried on the next reminder resync instead of poisoning
        // this date's cache for the rest of the scheduling window.
        continue;
      }
      final title =
          '${r.info.match.lesson.title} • ${DateFormat('EEE, d MMM').format(r.info.date)}';
      await _cacheDailyLessonReminder(
        language,
        r.info.date,
        _DailyLessonReminderCopy(
          title: title,
          body: dayTitle,
          payload: buildLessonPayload(
            lessonIndex: r.info.targetReadId,
            lessonTitle: r.info.match.lesson.title,
          ),
        ),
      );
    }
  }

  Future<_DailyLessonReminderCopy> _resolveDailyLessonReminderForDate({
    required ApiService api,
    required DateTime targetDate,
    required String language,
    required Map<String, _QuarterlyLessons> lessonsByQuarterly,
  }) async {
    final cached = await _readCachedDailyLessonReminder(language, targetDate);
    if (cached != null) return cached;

    try {
      final resolved = await _fetchDailyLessonReminderCopy(
        api: api,
        language: language,
        targetDate: targetDate,
        lessonsByQuarterly: lessonsByQuarterly,
      ).timeout(_dailyLessonLookupTimeout);
      if (resolved != null) {
        await _cacheDailyLessonReminder(language, targetDate, resolved);
        return resolved;
      }
    } catch (e) {
      debugPrint("Daily lesson reminder title lookup failed: $e");
    }
    // Unresolved dates fall back to a generic reminder for this scheduling
    // pass WITHOUT caching it, so the next resync retries the lookup.
    return _DailyLessonReminderCopy.generic(targetDate);
  }

  /// Returns the reminder copy for [targetDate], or null when the day's
  /// lesson title could not be resolved (no lesson match or fetch failure).
  /// A null result must not be cached — it signals "retry later".
  Future<_DailyLessonReminderCopy?> _fetchDailyLessonReminderCopy({
    required ApiService api,
    required String language,
    required DateTime targetDate,
    required Map<String, _QuarterlyLessons> lessonsByQuarterly,
  }) async {
    _DatedLessonMatch? match;
    for (final entry in lessonsByQuarterly.values) {
      final lesson = _findLessonForDate(entry.lessons, targetDate);
      if (lesson != null) {
        match = _DatedLessonMatch(quarterly: entry.quarterly, lesson: lesson);
        break;
      }
    }
    if (match == null) {
      return null;
    }

    final matchedLesson = match.lesson;
    final targetReadId = _buildLessonReadId(
      quarterlyId: match.quarterly.id,
      lesson: matchedLesson,
      targetDate: targetDate,
      language: language,
    );

    var dayTitle = '';
    try {
      final content = await api
          .fetchLessonContent(targetReadId, language: language)
          .timeout(_dailyLessonLookupTimeout);
      dayTitle = _dailyLessonTitleFromContent(content);
    } catch (e) {
      debugPrint("Daily reminder day title fetch failed: $e");
    }
    if (dayTitle.isEmpty) {
      return null;
    }

    final title =
        '${matchedLesson.title} • ${DateFormat('EEE, d MMM').format(targetDate)}';
    return _DailyLessonReminderCopy(
      title: title,
      body: dayTitle,
      payload: buildLessonPayload(
        lessonIndex: targetReadId,
        lessonTitle: matchedLesson.title,
      ),
    );
  }

  List<Quarterly> _prioritizedDailyLessonQuarterlies(
    List<Quarterly> quarterlies,
  ) {
    final standardAdult = <Quarterly>[];
    final others = <Quarterly>[];
    for (final quarterly in quarterlies) {
      if (_isStandardAdultQuarterly(quarterly)) {
        standardAdult.add(quarterly);
      } else {
        others.add(quarterly);
      }
    }
    return [...standardAdult, ...others];
  }

  bool _isStandardAdultQuarterly(Quarterly quarterly) {
    return RegExp(r'^\d{4}-\d{2}$').hasMatch(_quarterlySlug(quarterly.id));
  }

  String _quarterlySlug(String quarterlyId) {
    final clean = quarterlyId.replaceAll('quarterlies/', '').trim();
    if (clean.contains('/')) return clean.split('/').last;
    return clean;
  }

  Lesson? _findLessonForDate(List<Lesson> lessons, DateTime targetDate) {
    final dateFormat = DateFormat("dd/MM/yyyy");
    for (final lesson in lessons) {
      try {
        final start = dateFormat.parse(lesson.startDate);
        final end = dateFormat.parse(lesson.endDate);
        final date = DateTime(
          targetDate.year,
          targetDate.month,
          targetDate.day,
        );
        if ((date.isAtSameMomentAs(start) || date.isAfter(start)) &&
            (date.isAtSameMomentAs(end) || date.isBefore(end))) {
          return lesson;
        }
      } catch (_) {}
    }
    return null;
  }

  String _buildLessonReadId({
    required String quarterlyId,
    required Lesson lesson,
    required DateTime targetDate,
    required String language,
  }) {
    final dateFormat = DateFormat("dd/MM/yyyy");
    var cleanQuarterlyId = quarterlyId.replaceAll('quarterlies/', '').trim();
    if (!cleanQuarterlyId.startsWith('en/') &&
        !cleanQuarterlyId.startsWith('sw/')) {
      cleanQuarterlyId = '$language/$cleanQuarterlyId';
    }

    var lessonId = lesson.id.trim();
    if (lessonId.contains('/')) {
      lessonId = lessonId.split('/').last;
    }

    var dayIndex = 1;
    try {
      final start = dateFormat.parse(lesson.startDate);
      dayIndex = targetDate.difference(start).inDays + 1;
    } catch (_) {}
    dayIndex = dayIndex.clamp(1, 7);
    final dayString = dayIndex.toString().padLeft(2, '0');

    return '$cleanQuarterlyId/$lessonId/$dayString';
  }

  String _dailyReminderCachePrefix(String language, DateTime date) {
    // v5: v4 could permanently cache the generic "Daily lesson study" body
    // when a transient fetch failure occurred, hiding the real day title.
    return 'daily_lesson_reminder_dateaware_v5_${language}_${DateFormat('yyyyMMdd').format(date)}';
  }

  String _dailyLessonTitleFromContent(LessonContent? content) {
    if (content == null) return '';

    final contentTitle = (content.title ?? '').trim();
    if (_isUsableDailyLessonTitle(contentTitle)) return contentTitle;

    for (final day in content.days ?? const <Day>[]) {
      final title = day.title.trim();
      if (_isUsableDailyLessonTitle(title)) return title;
    }

    return '';
  }

  bool _isUsableDailyLessonTitle(String value) {
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) return false;
    return normalized != 'content unavailable' &&
        normalized != 'lesson content unavailable' &&
        normalized != 'error loading' &&
        normalized != 'unavailable';
  }

  Future<_DailyLessonReminderCopy?> _readCachedDailyLessonReminder(
    String language,
    DateTime date,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _dailyReminderCachePrefix(language, date);
    final title = prefs.getString('$prefix.title')?.trim();
    final body = prefs.getString('$prefix.body')?.trim();
    final payload = prefs.getString('$prefix.payload')?.trim();
    if (title == null ||
        title.isEmpty ||
        body == null ||
        body.isEmpty ||
        payload == null ||
        payload.isEmpty) {
      return null;
    }
    return _DailyLessonReminderCopy(title: title, body: body, payload: payload);
  }

  Future<void> _cacheDailyLessonReminder(
    String language,
    DateTime date,
    _DailyLessonReminderCopy copy,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _dailyReminderCachePrefix(language, date);
    await prefs.setString('$prefix.title', copy.title);
    await prefs.setString('$prefix.body', copy.body);
    await prefs.setString('$prefix.payload', copy.payload);
  }

  static bool isSabbathHoursNow({
    int sabbathStartHour = 18,
    int sabbathStartMinute = 0,
  }) {
    final now = DateTime.now();
    if (now.weekday == DateTime.friday) {
      if (now.hour > sabbathStartHour) return true;
      if (now.hour == sabbathStartHour && now.minute >= sabbathStartMinute) {
        return true;
      }
    }
    if (now.weekday == DateTime.saturday) {
      if (now.hour < sabbathStartHour) return true;
      if (now.hour == sabbathStartHour && now.minute < sabbathStartMinute) {
        return true;
      }
    }
    return false;
  }

  Future<void> scheduleStreakNudge() async {
    await cancelNotification(streakNudgeId);
    if (isSabbathHoursNow()) return;
    final box = await Hive.openBox('reading_streaks');
    final lastReadAt = box.get('last_read_at') as String?;
    if (lastReadAt == null) return;
    final lastRead = DateTime.tryParse(lastReadAt);
    if (lastRead == null) return;
    final now = DateTime.now();
    final isToday =
        lastRead.year == now.year &&
        lastRead.month == now.month &&
        lastRead.day == now.day;
    if (isToday) return;
    final snapshot = await ReadingStreakService.getSnapshot();
    if (snapshot.currentStreak < 3) return;
    await scheduleDailyNotification(
      id: streakNudgeId,
      title: 'Keep Your Streak',
      body:
          "Keep your ${snapshot.currentStreak}-day streak alive — today's reading is waiting.",
      time: const TimeOfDay(hour: 19, minute: 0),
      payload: 'open_today_lesson',
    );
  }

  Future<void> scheduleLapseNotification() async {
    await cancelNotification(lapseNudgeId);
    if (isSabbathHoursNow()) return;
    final prefs = await SharedPreferences.getInstance();
    final lastNotified = prefs.getString('last_lapse_notified_at');
    if (lastNotified != null) {
      final notified = DateTime.tryParse(lastNotified);
      if (notified != null && DateTime.now().difference(notified).inDays < 5) {
        return;
      }
    }
    final box = await Hive.openBox('reading_streaks');
    final lastReadAt = box.get('last_read_at') as String?;
    if (lastReadAt == null) return;
    final lastRead = DateTime.tryParse(lastReadAt);
    if (lastRead == null) return;
    final daysSince = DateTime.now().difference(lastRead).inDays;
    if (daysSince < 5 || daysSince > 7) return;
    final lastLesson = box.get('last_read_source') as String? ?? 'your lesson';
    await scheduleDailyNotification(
      id: lapseNudgeId,
      title: "We've Missed You",
      body: "It's been a week — pick up where you left off in $lastLesson.",
      time: const TimeOfDay(hour: 10, minute: 0),
      payload: 'open_today_lesson',
    );
    await prefs.setString(
      'last_lapse_notified_at',
      DateTime.now().toIso8601String(),
    );
  }

  Future<void> scheduleWeeklySabbathNotification({
    int sabbathHour = 18,
    int sabbathMinute = 30,
  }) async {
    final verse = _sabbathVerseOfWeek();
    final reference = _extractReferenceFromSabbathVerse(verse);
    final details = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _sabbathReminderChannelId,
        'Sabbath Reminders',
        channelDescription: 'Sabbath start reminder with Bible verse',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        playSound: true,
        enableVibration: true,
        visibility: fln.NotificationVisibility.public,
        category: fln.AndroidNotificationCategory.reminder,
        styleInformation: fln.BigTextStyleInformation(verse),
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
        colorized: true,
        actions: _androidActions,
      ),
      iOS: const fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    await flutterLocalNotificationsPlugin.cancel(id: sabbathReminderId);
    final nextFriday = _nextWeekdayAtTime(
      DateTime.friday,
      sabbathHour,
      sabbathMinute,
    );
    final useExact = await canScheduleExactAlarms();
    final primaryMode = useExact
        ? fln.AndroidScheduleMode.exactAllowWhileIdle
        : fln.AndroidScheduleMode.inexactAllowWhileIdle;
    try {
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: sabbathReminderId,
        title: 'Happy Sabbath',
        body: verse,
        scheduledDate: nextFriday,
        notificationDetails: details,
        payload: buildBiblePayload(reference),
        androidScheduleMode: primaryMode,
        matchDateTimeComponents: fln.DateTimeComponents.dayOfWeekAndTime,
      );
    } catch (e) {
      debugPrint(
        'Exact Sabbath scheduling failed. Falling back to inexact mode: $e',
      );
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: sabbathReminderId,
        title: 'Happy Sabbath',
        body: verse,
        scheduledDate: nextFriday,
        notificationDetails: details,
        payload: buildBiblePayload(reference),
        androidScheduleMode: fln.AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: fln.DateTimeComponents.dayOfWeekAndTime,
      );
    }
    try {
      await NotificationHistoryService.addPendingScheduled(
        id: sabbathReminderId.toString(),
        title: 'Happy Sabbath',
        body: verse,
        payload: buildBiblePayload(reference),
        scheduledFor: nextFriday,
      );
    } catch (e) {
      debugPrint("Failed to record pending Sabbath reminder: $e");
    }

    debugPrint('Scheduled weekly Sabbath reminder. Next: $nextFriday');
  }

  Future<void> cancelSabbathNotification() async {
    await flutterLocalNotificationsPlugin.cancel(id: sabbathReminderId);
  }

  Future<void> cancelNotification(int id) async {
    await flutterLocalNotificationsPlugin.cancel(id: id);
    await NotificationHistoryService.cancelPending(id.toString());
  }

  Future<void> cancelAll() async {
    await flutterLocalNotificationsPlugin.cancelAll();
    await NotificationHistoryService.clearAllPending();
  }

  Future<bool> isNotificationScheduled(int id) async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    return pending.any((request) => request.id == id);
  }

  Future<void> showLocalNotification({
    required int id,
    required String title,
    required String body,
    String payload = 'open_app',
  }) async {
    await flutterLocalNotificationsPlugin.show(
      id: id,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: const fln.NotificationDetails(
        android: fln.AndroidNotificationDetails(
          _inAppChannelId,
          'App Notifications',
          channelDescription: 'In-app notifications and alerts',
          importance: fln.Importance.high,
          priority: fln.Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: fln.NotificationVisibility.public,
          icon: _notificationSmallIcon,
          color: _notificationAccentColor,
          colorized: true,
        ),
        iOS: fln.DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  Future<void> showTestNotification() async {
    await flutterLocalNotificationsPlugin.show(
      id: 9901,
      title: 'Sabbath School',
      body: "Test reminder delivered successfully.",
      payload: 'open_today_lesson',
      notificationDetails: const fln.NotificationDetails(
        android: fln.AndroidNotificationDetails(
          _dailyReminderChannelId,
          'Daily Study Reminders',
          channelDescription: 'Reminds you to study the lesson daily',
          importance: fln.Importance.max,
          priority: fln.Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: fln.NotificationVisibility.public,
          category: fln.AndroidNotificationCategory.reminder,
          icon: _notificationSmallIcon,
          color: _notificationAccentColor,
          colorized: true,
          actions: _androidActions,
        ),
        iOS: fln.DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  Future<void> showSabbathTestNotification() async {
    final verse = _sabbathVerseOfWeek();
    final reference = _extractReferenceFromSabbathVerse(verse);
    await flutterLocalNotificationsPlugin.show(
      id: 9902,
      title: 'Happy Sabbath',
      body: verse,
      payload: buildBiblePayload(reference),
      notificationDetails: fln.NotificationDetails(
        android: fln.AndroidNotificationDetails(
          _sabbathReminderChannelId,
          'Sabbath Reminders',
          channelDescription: 'Sabbath start reminder with Bible verse',
          importance: fln.Importance.max,
          priority: fln.Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: fln.NotificationVisibility.public,
          category: fln.AndroidNotificationCategory.reminder,
          icon: _notificationSmallIcon,
          color: _notificationAccentColor,
          colorized: true,
          styleInformation: fln.BigTextStyleInformation(verse),
          actions: _androidActions,
        ),
        iOS: const fln.DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
    );
  }

  Future<bool> canScheduleExactAlarms() async {
    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          fln.AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImplementation == null) return true;
    try {
      return await androidImplementation.canScheduleExactNotifications() ??
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> resyncReminderFromStorage() async {
    try {
      await NotificationHistoryService.load();
    } catch (e) {
      debugPrint("Failed to promote due pending reminders before resync: $e");
    }

    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool('reminder_enabled') ?? false;
    if (!enabled) {
      await cancelDailyLessonReminderQueue();
      return;
    }

    final hour = prefs.getInt('reminder_hour') ?? 8;
    final minute = prefs.getInt('reminder_minute') ?? 0;
    final lang = (prefs.getString('app_language') ?? 'en').trim();
    final resolvedLang = (lang == 'sw') ? 'sw' : 'en';
    await scheduleDailyLessonReminderQueue(
      time: TimeOfDay(hour: hour, minute: minute),
      language: resolvedLang,
    );
  }

  Future<void> resyncSabbathReminderFromStorage() async {
    await scheduleWeeklySabbathNotification(sabbathHour: 18, sabbathMinute: 30);
  }

  Future<void> debugDumpPendingReminders() async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    final summary = pending
        .map((e) => '${e.id}:${e.title ?? ''} payload=${e.payload ?? ''}')
        .join(' | ');
    debugPrint('Pending notifications count=${pending.length} => $summary');
  }

  tz.TZDateTime _nextInstanceOfTime(
    TimeOfDay time, {
    bool allowNearPastTrigger = false,
  }) {
    final DateTime nowLocal = DateTime.now();
    DateTime nextLocal = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day,
      time.hour,
      time.minute,
    );
    tz.TZDateTime scheduledDate = tz.TZDateTime.from(nextLocal, tz.local);
    final now = tz.TZDateTime.now(tz.local);

    if (scheduledDate.isBefore(now)) {
      final difference = now.difference(scheduledDate);
      if (allowNearPastTrigger && difference.inMinutes < 10) {
        scheduledDate = now.add(const Duration(seconds: 20));
      } else {
        nextLocal = nextLocal.add(const Duration(days: 1));
        scheduledDate = tz.TZDateTime.from(nextLocal, tz.local);
      }
    }
    return scheduledDate;
  }

  tz.TZDateTime _nextWeekdayAtTime(int weekday, int hour, int minute) {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    while (scheduled.weekday != weekday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  String _sabbathVerseOfWeek() {
    const verses = <String>[
      '\u201cRemember the sabbath day, to keep it holy.\u201d \u2014 Exodus 20:8',
      '\u201cIf thou turn away thy foot from the sabbath... then shalt thou delight thyself in the Lord.\u201d \u2014 Isaiah 58:13-14',
      '\u201cThe sabbath was made for man...\u201d \u2014 Mark 2:27',
      '\u201cThere remaineth therefore a rest to the people of God.\u201d \u2014 Hebrews 4:9',
      '\u201cPray for one another.\u201d \u2014 James 5:16',
      '\u201cThe joy of the Lord is your strength.\u201d \u2014 Nehemiah 8:10',
    ];
    final week =
        DateTime.now().millisecondsSinceEpoch ~/
        const Duration(days: 7).inMilliseconds;
    return verses[week % verses.length];
  }

  String _extractReferenceFromSabbathVerse(String verse) {
    final cleaned = verse
        .replaceAll('\u201c', '')
        .replaceAll('\u201d', '')
        .trim();
    if (cleaned.contains('\u2014')) {
      final reference = cleaned.split('\u2014').last.trim();
      if (reference.isNotEmpty) return reference;
    }
    final match = RegExp(
      r'([1-3]?\s?[A-Za-z]+\s+\d+:\d+(?:-\d+)?)',
    ).firstMatch(cleaned);
    return match?.group(1)?.trim() ?? 'Exodus 20:8';
  }
}

class _QuarterlyLessons {
  final Quarterly quarterly;
  final List<Lesson> lessons;

  const _QuarterlyLessons({required this.quarterly, required this.lessons});
}

class _DayResolveInfo {
  final DateTime date;
  final String targetReadId;
  final _DatedLessonMatch match;

  const _DayResolveInfo({
    required this.date,
    required this.targetReadId,
    required this.match,
  });
}

class _DatedLessonMatch {
  final Quarterly quarterly;
  final Lesson lesson;

  const _DatedLessonMatch({required this.quarterly, required this.lesson});
}

class _DailyLessonReminderCopy {
  final String title;
  final String body;
  final String payload;

  const _DailyLessonReminderCopy({
    required this.title,
    required this.body,
    required this.payload,
  });

  factory _DailyLessonReminderCopy.generic(DateTime date) {
    return _DailyLessonReminderCopy(
      title: "Sabbath School",
      body:
          "It's time for your daily lesson study \u2022 ${DateFormat('EEE, d MMM').format(date)}",
      payload: 'open_today_lesson',
    );
  }
}
