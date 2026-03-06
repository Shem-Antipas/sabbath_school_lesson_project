import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
// ✅ FIX 1: Add 'as fln' to alias the package. This prevents namespace collisions.
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';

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

  Future<void> init() async {
    await _configureLocalTimezone();

    const fln.AndroidInitializationSettings initializationSettingsAndroid =
        fln.AndroidInitializationSettings('@mipmap/launcher_icon');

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
      final dynamic locationName = await FlutterTimezone.getLocalTimezone();
      final name = locationName.toString().trim();
      if (name.isNotEmpty) {
        candidates.add(name);
        candidates.add(name.replaceAll(' ', '_'));
        addOffsetCandidates(name);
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
        'daily_reminder_channel',
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        icon: '@mipmap/launcher_icon',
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
        : fln.AndroidScheduleMode.alarmClock;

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
          'daily_reminder_channel',
          'Daily Study Reminders',
          channelDescription: 'Reminds you to study the lesson daily',
          importance: fln.Importance.max,
          priority: fln.Priority.high,
          icon: '@mipmap/launcher_icon',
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
      await cancelNotification(0);
      return;
    }

    final hour = prefs.getInt('reminder_hour') ?? 8;
    final minute = prefs.getInt('reminder_minute') ?? 0;
    await scheduleDailyNotification(
      id: 0,
      title: "Sabbath School",
      body: "It's time for your daily lesson study!",
      time: TimeOfDay(hour: hour, minute: minute),
    );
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
}
