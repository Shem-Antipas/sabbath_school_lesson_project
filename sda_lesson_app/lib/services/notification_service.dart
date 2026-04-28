import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
// ✅ FIX 1: Add 'as fln' to alias the package. This prevents namespace collisions.
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'api_service.dart';
import '../models/lesson.dart';
import '../models/lesson_content.dart' as lesson_reader;

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  // ✅ FIX 2: Use the alias 'fln' for the plugin instance
  final fln.FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      fln.FlutterLocalNotificationsPlugin();
  final StreamController<String?> _notificationTapController =
      StreamController<String?>.broadcast();
  String _resolvedTzName = 'UTC';
  static const int dailyReminderId = 0;
  static const int sabbathReminderId = 1;
  static const int dailyReminderBaseId = 1000;
  static const int dailyReminderWindowDays = 21;
  static const String _openLessonPayloadPrefix = 'open_lesson|';
  static const String _openBiblePayloadPrefix = 'open_bible_verse|';
  static const String _notificationSmallIcon = 'ic_notification';
  static const String _dailyReminderChannelId = 'daily_study_reminders_v2';
  static const String _sabbathReminderChannelId = 'sabbath_start_reminders_v2';
  static const Color _notificationAccentColor = Color(0xFF0B2E63);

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
      // ✅ FIX 3: Use 'settings' (Required for v20.1.0)
      settings: initializationSettings,
      onDidReceiveNotificationResponse: (fln.NotificationResponse response) {
        final resolvedPayload = _payloadFromResponse(response);
        debugPrint(
          "Notification tapped: payload=${response.payload}, action=${response.actionId}, resolved=$resolvedPayload",
        );
        _notificationTapController.add(resolvedPayload);
      },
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

    await androidImplementation.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        description: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
      ),
    );
    await androidImplementation.createNotificationChannel(
      const fln.AndroidNotificationChannel(
        _sabbathReminderChannelId,
        'Sabbath Reminders',
        description: 'Sabbath start reminder with Bible verse',
        importance: fln.Importance.max,
      ),
    );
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
      // Note: Etc/GMT sign is inverted by IANA convention.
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

      // Request exact alarm capability when needed (Android 12+).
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

    // iOS permission state is not exposed the same way here. Treat as allowed
    // after init so scheduling can proceed and iOS decides presentation.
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
    await debugDumpPendingReminders();
  }

  Future<void> scheduleDailyNotification({
    required int id,
    required String title,
    required String body,
    required TimeOfDay time,
    String payload = 'open_today_lesson',
    bool allowNearPastTrigger = false,
  }) async {
    final scheduledDate = _nextInstanceOfTime(
      time,
      allowNearPastTrigger: allowNearPastTrigger,
    );
    const notificationDetails = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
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

    // Replace any previous reminder with same id.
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
        matchDateTimeComponents: fln.DateTimeComponents.time,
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
        matchDateTimeComponents: fln.DateTimeComponents.time,
      );
    }

    await debugDumpPendingReminders();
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
    for (int i = 0; i < dailyReminderWindowDays; i++) {
      await flutterLocalNotificationsPlugin.cancel(id: dailyReminderBaseId + i);
    }
  }

  Future<void> scheduleDailyLessonReminderQueue({
    required TimeOfDay time,
    bool allowNearPastTrigger = false,
    String language = 'en',
  }) async {
    await cancelDailyLessonReminderQueue();

    List<_DailyReminderPlan> plans = const <_DailyReminderPlan>[];
    try {
      plans =
          await _buildDailyReminderPlans(
            language: language,
            time: time,
            allowNearPastTrigger: allowNearPastTrigger,
          ).timeout(
            const Duration(seconds: 8),
            onTimeout: () {
              debugPrint(
                'Daily lesson reminder payload lookup timed out. '
                'Scheduling generic reminder fallback.',
              );
              return const <_DailyReminderPlan>[];
            },
          );
    } catch (e) {
      debugPrint(
        'Daily lesson reminder payload lookup failed. '
        'Scheduling generic reminder fallback: $e',
      );
      plans = const <_DailyReminderPlan>[];
    }

    if (plans.isEmpty) {
      await scheduleDailyNotification(
        id: dailyReminderId,
        title: "Sabbath School",
        body: "It's time for your daily lesson study!",
        time: time,
        payload: 'open_today_lesson',
        allowNearPastTrigger: allowNearPastTrigger,
      );
      return;
    }

    const notificationDetails = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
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
      } catch (_) {
        useExact = false;
      }
    }

    final mode = useExact
        ? fln.AndroidScheduleMode.exactAllowWhileIdle
        : fln.AndroidScheduleMode.inexactAllowWhileIdle;

    var scheduledAny = false;
    for (int i = 0; i < plans.length; i++) {
      final plan = plans[i];
      final id = dailyReminderBaseId + i;
      try {
        await flutterLocalNotificationsPlugin.zonedSchedule(
          id: id,
          title: plan.title,
          body: plan.body,
          scheduledDate: plan.scheduledDate,
          notificationDetails: notificationDetails,
          payload: plan.payload,
          androidScheduleMode: mode,
        );
        scheduledAny = true;
      } catch (_) {
        try {
          await flutterLocalNotificationsPlugin.zonedSchedule(
            id: id,
            title: plan.title,
            body: plan.body,
            scheduledDate: plan.scheduledDate,
            notificationDetails: notificationDetails,
            payload: plan.payload,
            androidScheduleMode: fln.AndroidScheduleMode.inexactAllowWhileIdle,
          );
          scheduledAny = true;
        } catch (e) {
          debugPrint('Failed to schedule daily reminder id=$id: $e');
        }
      }
    }

    if (!scheduledAny) {
      debugPrint(
        'No lesson-specific daily reminders were scheduled. '
        'Scheduling generic daily fallback.',
      );
      await scheduleDailyNotification(
        id: dailyReminderId,
        title: "Sabbath School",
        body: "It's time for your daily lesson study!",
        time: time,
        payload: 'open_today_lesson',
        allowNearPastTrigger: allowNearPastTrigger,
      );
      return;
    }

    await debugDumpPendingReminders();
    debugPrint(
      "Scheduled ${plans.length} daily lesson reminders at "
      "${time.hour}:${time.minute.toString().padLeft(2, '0')}",
    );
  }

  Future<void> scheduleWeeklySabbathNotification() async {
    final verse = _sabbathVerseOfWeek();
    final reference = _extractReferenceFromSabbathVerse(verse);
    final details = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _sabbathReminderChannelId,
        'Sabbath Reminders',
        channelDescription: 'Sabbath start reminder with Bible verse',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        styleInformation: fln.BigTextStyleInformation(verse),
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
        actions: _androidActions,
      ),
      iOS: const fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    await flutterLocalNotificationsPlugin.cancel(id: sabbathReminderId);
    final nextFriday = _nextFridayAtSixThirty();
    try {
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: sabbathReminderId,
        title: 'Happy Sabbath',
        body: verse,
        scheduledDate: nextFriday,
        notificationDetails: details,
        payload: buildBiblePayload(reference),
        androidScheduleMode: fln.AndroidScheduleMode.exactAllowWhileIdle,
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
    debugPrint('Scheduled weekly Sabbath reminder. Next: $nextFriday');
  }

  Future<void> cancelSabbathNotification() async {
    await flutterLocalNotificationsPlugin.cancel(id: sabbathReminderId);
  }

  Future<void> cancelNotification(int id) async {
    await flutterLocalNotificationsPlugin.cancel(id: id);
  }

  Future<void> cancelAll() async {
    await flutterLocalNotificationsPlugin.cancelAll();
  }

  Future<bool> isNotificationScheduled(int id) async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    return pending.any((request) => request.id == id);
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
          icon: _notificationSmallIcon,
          color: _notificationAccentColor,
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
          icon: _notificationSmallIcon,
          color: _notificationAccentColor,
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

  Future<void> scheduleDiagnosticNotificationIn30Seconds() async {
    final scheduledDate = tz.TZDateTime.now(
      tz.local,
    ).add(const Duration(seconds: 30));
    final useExact = await canScheduleExactAlarms();
    final mode = useExact
        ? fln.AndroidScheduleMode.exactAllowWhileIdle
        : fln.AndroidScheduleMode.inexactAllowWhileIdle;

    const details = fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        _dailyReminderChannelId,
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        icon: _notificationSmallIcon,
        color: _notificationAccentColor,
        actions: _androidActions,
      ),
      iOS: fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    await flutterLocalNotificationsPlugin.cancel(id: 9903);
    try {
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: 9903,
        title: 'Scheduled reminder test',
        body: 'This scheduled test should appear about 30 seconds later.',
        scheduledDate: scheduledDate,
        notificationDetails: details,
        payload: 'open_app',
        androidScheduleMode: mode,
      );
    } catch (e) {
      debugPrint('Exact diagnostic scheduling failed, retrying inexact: $e');
      await flutterLocalNotificationsPlugin.zonedSchedule(
        id: 9903,
        title: 'Scheduled reminder test',
        body: 'This scheduled test should appear about 30 seconds later.',
        scheduledDate: scheduledDate,
        notificationDetails: details,
        payload: 'open_app',
        androidScheduleMode: fln.AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }

    await debugDumpPendingReminders();
    debugPrint(
      'Scheduled diagnostic notification for $scheduledDate '
      '(exact=$useExact, mode=$mode, tz=$_resolvedTzName)',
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
    // Always keep Sabbath reminder active by default.
    // Delivery still depends on OS notification permission.
    await scheduleWeeklySabbathNotification();
  }

  Future<void> debugDumpPendingReminders() async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    final summary = pending
        .map((e) => '${e.id}:${e.title ?? ''} payload=${e.payload ?? ''}')
        .join(' | ');
    debugPrint('Pending notifications count=${pending.length} => $summary');
  }

  Future<NotificationDiagnostics> getDiagnostics() async {
    final pending = await flutterLocalNotificationsPlugin
        .pendingNotificationRequests();
    final notificationsAllowed = await areNotificationsAllowed();
    final exactAlarmsAllowed = await canScheduleExactAlarms();
    final dailyScheduled = pending.any(
      (request) =>
          request.id == dailyReminderId ||
          (request.id >= dailyReminderBaseId &&
              request.id < dailyReminderBaseId + dailyReminderWindowDays),
    );
    final sabbathScheduled = pending.any(
      (request) => request.id == sabbathReminderId,
    );
    final diagnosticScheduled = pending.any((request) => request.id == 9903);

    return NotificationDiagnostics(
      notificationsAllowed: notificationsAllowed,
      exactAlarmsAllowed: exactAlarmsAllowed,
      dailyScheduled: dailyScheduled,
      sabbathScheduled: sabbathScheduled,
      diagnosticScheduled: diagnosticScheduled,
      timezoneName: _resolvedTzName,
      pendingCount: pending.length,
      pendingSummary: pending
          .map((e) => '${e.id}: ${e.title ?? 'Untitled'}')
          .join('\n'),
    );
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
        // For testing from Settings: if user picks a very recent past time,
        // trigger shortly instead of waiting until tomorrow.
        scheduledDate = now.add(const Duration(seconds: 20));
      } else {
        nextLocal = nextLocal.add(const Duration(days: 1));
        scheduledDate = tz.TZDateTime.from(nextLocal, tz.local);
      }
    }
    return scheduledDate;
  }

  tz.TZDateTime _nextFridayAtSixThirty() {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      18,
      30,
    );

    while (scheduled.weekday != DateTime.friday || !scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  String _sabbathVerseOfWeek() {
    const verses = <String>[
      '“Remember the sabbath day, to keep it holy.” — Exodus 20:8',
      '“If thou turn away thy foot from the sabbath... then shalt thou delight thyself in the Lord.” — Isaiah 58:13-14',
      '“The sabbath was made for man...” — Mark 2:27',
      '“There remaineth therefore a rest to the people of God.” — Hebrews 4:9',
      '“Pray for one another.” — James 5:16',
      '“The joy of the Lord is your strength.” — Nehemiah 8:10',
    ];
    final week =
        DateTime.now().millisecondsSinceEpoch ~/
        const Duration(days: 7).inMilliseconds;
    return verses[week % verses.length];
  }

  String _extractReferenceFromSabbathVerse(String verse) {
    final cleaned = verse.replaceAll('“', '').replaceAll('”', '').trim();
    if (cleaned.contains('—')) {
      final reference = cleaned.split('—').last.trim();
      if (reference.isNotEmpty) return reference;
    }
    final match = RegExp(
      r'([1-3]?\s?[A-Za-z]+\s+\d+:\d+(?:-\d+)?)',
    ).firstMatch(cleaned);
    return match?.group(1)?.trim() ?? 'Exodus 20:8';
  }

  Future<List<_DailyReminderPlan>> _buildDailyReminderPlans({
    required String language,
    required TimeOfDay time,
    required bool allowNearPastTrigger,
  }) async {
    final api = ApiService();
    final dateFormat = DateFormat("dd/MM/yyyy");
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nowTz = tz.TZDateTime.now(tz.local);
    final List<_DailyReminderPlan> plans = [];

    List<QuarterlySafe> quarterlies = [];
    try {
      final fetched = await api.getQuarterlies(language);
      quarterlies = fetched
          .map((q) => QuarterlySafe(id: q.id, title: q.title))
          .toList();
    } catch (_) {
      return plans;
    }
    if (quarterlies.isEmpty) return plans;

    final currentQuarterly = quarterlies.first;

    List<Lesson> lessons = [];
    try {
      lessons = await api.fetchLessons(currentQuarterly.id, language: language);
    } catch (_) {
      return plans;
    }
    if (lessons.isEmpty) return plans;

    final Map<String, lesson_reader.LessonContent?> weeklyContentCache =
        <String, lesson_reader.LessonContent?>{};

    for (int dayOffset = 0; dayOffset < dailyReminderWindowDays; dayOffset++) {
      final targetDate = today.add(Duration(days: dayOffset));
      final matched = _matchLessonForDate(
        targetDate: targetDate,
        lessons: lessons,
        dateFormat: dateFormat,
      );
      if (matched == null) continue;

      final dayIndex = _resolveDayIndexForDate(
        targetDate: targetDate,
        lessonStartDate: matched.startDate,
        dateFormat: dateFormat,
      );
      final daySegment = dayIndex.toString().padLeft(2, '0');

      String cleanQId = currentQuarterly.id.replaceAll('quarterlies/', '');
      if (!cleanQId.startsWith('en/') && !cleanQId.startsWith('sw/')) {
        cleanQId = "$language/$cleanQId";
      }

      String lessonId = matched.id;
      if (lessonId.contains('/')) {
        lessonId = lessonId.split('/').last;
      }
      final String parentIndex = "$cleanQId/$lessonId";
      final String lessonIndex = "$parentIndex/$daySegment";

      String dayTitle = _weekdayLabelForIndex(dayIndex);
      try {
        lesson_reader.LessonContent? weeklyContent =
            weeklyContentCache[parentIndex];
        if (!weeklyContentCache.containsKey(parentIndex)) {
          weeklyContent = await api.fetchLessonContent(
            parentIndex,
            language: language,
          );
          weeklyContentCache[parentIndex] = weeklyContent;
        }

        final days = weeklyContent?.days ?? const <lesson_reader.Day>[];
        for (final day in days) {
          final id = day.id.trim();
          final idx = day.index.trim();
          if (_matchesDayToken(id, daySegment) ||
              _matchesDayToken(idx, daySegment)) {
            final candidate = day.title.trim();
            if (candidate.isNotEmpty) {
              dayTitle = candidate;
            }
            break;
          }
        }
      } catch (_) {}

      final scheduledLocal = DateTime(
        targetDate.year,
        targetDate.month,
        targetDate.day,
        time.hour,
        time.minute,
      );
      var scheduledDate = tz.TZDateTime.from(scheduledLocal, tz.local);
      if (scheduledDate.isBefore(nowTz)) {
        final diff = nowTz.difference(scheduledDate);
        if (dayOffset == 0 &&
            allowNearPastTrigger &&
            diff.inMinutes < 10 &&
            diff.inSeconds >= 0) {
          scheduledDate = nowTz.add(const Duration(seconds: 20));
        } else {
          continue;
        }
      }

      final dateLabel = DateFormat('EEE, d MMM').format(targetDate);
      final reminderTitle = dayTitle.trim().isEmpty ? matched.title : dayTitle;
      final reminderBody = "${matched.title} • $dateLabel";
      final payload = buildLessonPayload(
        lessonIndex: lessonIndex,
        lessonTitle: reminderTitle,
      );

      plans.add(
        _DailyReminderPlan(
          title: reminderTitle,
          body: reminderBody,
          payload: payload,
          scheduledDate: scheduledDate,
        ),
      );
    }

    return plans;
  }

  Lesson? _matchLessonForDate({
    required DateTime targetDate,
    required List<Lesson> lessons,
    required DateFormat dateFormat,
  }) {
    for (final lesson in lessons) {
      try {
        final start = dateFormat.parse(lesson.startDate);
        final end = dateFormat.parse(lesson.endDate);
        if ((targetDate.isAtSameMomentAs(start) || targetDate.isAfter(start)) &&
            (targetDate.isAtSameMomentAs(end) || targetDate.isBefore(end))) {
          return lesson;
        }
      } catch (_) {}
    }
    return null;
  }

  int _resolveDayIndexForDate({
    required DateTime targetDate,
    required String lessonStartDate,
    required DateFormat dateFormat,
  }) {
    try {
      final start = dateFormat.parse(lessonStartDate);
      int day = targetDate.difference(start).inDays + 1;
      if (day < 1) day = 1;
      if (day > 7) day = 7;
      return day;
    } catch (_) {
      return 1;
    }
  }

  bool _matchesDayToken(String left, String right) {
    final l = left.trim().toLowerCase();
    final r = right.trim().toLowerCase();
    if (l.isEmpty || r.isEmpty) return false;
    if (l == r) return true;
    final li = int.tryParse(l);
    final ri = int.tryParse(r);
    if (li != null && ri != null) {
      return li == ri;
    }
    return false;
  }

  String _weekdayLabelForIndex(int dayIndex) {
    const labels = <String>[
      'Sabbath Afternoon',
      'Sunday',
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
    ];
    final idx = dayIndex - 1;
    if (idx >= 0 && idx < labels.length) return labels[idx];
    return 'Day $dayIndex';
  }
}

class _DailyReminderPlan {
  final String title;
  final String body;
  final String payload;
  final tz.TZDateTime scheduledDate;

  const _DailyReminderPlan({
    required this.title,
    required this.body,
    required this.payload,
    required this.scheduledDate,
  });
}

class QuarterlySafe {
  final String id;
  final String title;

  const QuarterlySafe({required this.id, required this.title});
}

class NotificationDiagnostics {
  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
  final bool dailyScheduled;
  final bool sabbathScheduled;
  final bool diagnosticScheduled;
  final String timezoneName;
  final int pendingCount;
  final String pendingSummary;

  const NotificationDiagnostics({
    required this.notificationsAllowed,
    required this.exactAlarmsAllowed,
    required this.dailyScheduled,
    required this.sabbathScheduled,
    required this.diagnosticScheduled,
    required this.timezoneName,
    required this.pendingCount,
    required this.pendingSummary,
  });
}
