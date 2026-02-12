import 'package:flutter/material.dart';
// ✅ FIX 1: Add 'as fln' to alias the package. This prevents namespace collisions.
import 'package:flutter_local_notifications/flutter_local_notifications.dart' as fln;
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

  Future<void> init() async {
    tz.initializeTimeZones();
    
    try {
      final dynamic locationName = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(locationName.toString()));
    } catch (e) {
      debugPrint("Could not get local timezone: $e");
      tz.setLocalLocation(tz.getLocation('UTC')); 
    }

    const fln.AndroidInitializationSettings initializationSettingsAndroid =
        fln.AndroidInitializationSettings('@mipmap/launcher_icon');

    const fln.DarwinInitializationSettings initializationSettingsDarwin =
        fln.DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const fln.InitializationSettings initializationSettings = fln.InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    await flutterLocalNotificationsPlugin.initialize(
      // ✅ FIX 3: Use 'settings' (Required for v20.1.0)
      settings: initializationSettings, 
      onDidReceiveNotificationResponse: (fln.NotificationResponse response) {
        debugPrint("Notification tapped: ${response.payload}");
      },
    );
  }

  Future<bool> requestPermissions() async {
    bool? androidGranted = false;
    bool? iosGranted = false;

    final androidImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            fln.AndroidFlutterLocalNotificationsPlugin>();
    
    if (androidImplementation != null) {
      androidGranted = await androidImplementation.requestNotificationsPermission();
    }

    final iosImplementation = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            fln.IOSFlutterLocalNotificationsPlugin>();
            
    if (iosImplementation != null) {
      iosGranted = await iosImplementation.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }

    return (androidGranted ?? false) || (iosGranted ?? false);
  }

  Future<void> scheduleDailyNotification({
  required int id,
  required String title,
  required String body,
  required TimeOfDay time,
}) async {
  
  await flutterLocalNotificationsPlugin.zonedSchedule(
    id: id,
    title: title,
    body: body,
    scheduledDate: _nextInstanceOfTime(time),
    notificationDetails: const fln.NotificationDetails(
      android: fln.AndroidNotificationDetails(
        'daily_reminder_channel',
        'Daily Study Reminders',
        channelDescription: 'Reminds you to study the lesson daily',
        importance: fln.Importance.max,
        priority: fln.Priority.high,
        icon: '@mipmap/launcher_icon',
      ),
      iOS: fln.DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    ),
    
    // ✅ FIX 4: Explicitly use the alias 'fln' to find the Enums
    androidScheduleMode: fln.AndroidScheduleMode.exactAllowWhileIdle,
        
    matchDateTimeComponents: fln.DateTimeComponents.time,
  );
  
  debugPrint("Scheduled daily notification for ${time.hour}:${time.minute}");
}
  Future<void> cancelNotification(int id) async {
    await flutterLocalNotificationsPlugin.cancel(id: id);
  }

  Future<void> cancelAll() async {
    await flutterLocalNotificationsPlugin.cancelAll();
  }

  tz.TZDateTime _nextInstanceOfTime(TimeOfDay time) {
    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    
    tz.TZDateTime scheduledDate = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      time.hour,
      time.minute,
    );

    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(const Duration(days: 1));
    }
    return scheduledDate;
  }
}