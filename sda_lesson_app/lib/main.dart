import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:intl/intl.dart';
import 'dart:async';

// --- IMPORTS ---
import 'screens/splash_screen.dart';
import 'providers/theme_provider.dart';
import 'providers/settings_provider.dart';
import 'utils/update_checker.dart';
import 'services/mpesa_service.dart'; // ✅ 1. ADD THIS IMPORT
import 'services/notification_service.dart';
import 'services/notification_history_service.dart';
import 'services/sync_service.dart';
import 'services/app_resume_state_service.dart';
import 'services/bible_api_service.dart';
import 'services/hymn_audio_handler.dart';
import 'models/lesson.dart';
import 'models/quarterly.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'providers/data_providers.dart';
import 'screens/main_navigation.dart';
import 'theme/app_theme.dart';
import 'utils/bible_reference_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Hive.initFlutter(); // ✅ Initialize Hive for Flutter
  await Hive.openBox('devotionals_cache');
  await Hive.openBox('library_list_box');

  debugPrint("🚀 Starting App Initialization...");

  try {
    // 1. Initialize Firebase
    debugPrint("🔥 Initializing Firebase...");
    await Firebase.initializeApp();
    debugPrint("✅ Firebase Initialized");
  } catch (e) {
    debugPrint("❌ Firebase Error: $e");
  }

  try {
    // 2. Initialize Audio Background
    debugPrint("🎵 Initializing Audio Background...");
    await initHymnAudioHandler();
    debugPrint("✅ Audio Background Initialized");
  } catch (e) {
    debugPrint("❌ Audio Background Error: $e");
  }

  try {
    // 3. ✅ INITIALIZE M-PESA SERVICE
    debugPrint("💳 Initializing M-Pesa Service...");

    // REMOVED 'await' because initialize() is synchronous
    MpesaService.initialize();

    debugPrint("✅ M-Pesa Initialized");
  } catch (e) {
    debugPrint("❌ M-Pesa Init Error: $e");
  }

  try {
    debugPrint("🔔 Initializing Notifications...");
    final notificationService = NotificationService();
    await notificationService.init();
    await notificationService.resyncReminderFromStorage().timeout(
      const Duration(seconds: 8),
      onTimeout: () => debugPrint("⚠️ Notification resync timed out (offline)"),
    );
    await notificationService.resyncSabbathReminderFromStorage().timeout(
      const Duration(seconds: 8),
      onTimeout: () =>
          debugPrint("⚠️ Sabbath reminder resync timed out (offline)"),
    );
    debugPrint("✅ Notifications Initialized");
  } catch (e) {
    debugPrint("❌ Notification Init Error: $e");
  }

  // Clean up stale/duplicate notification history entries from previous versions
  unawaited(NotificationHistoryService.deduplicate());

  try {
    debugPrint("🔄 Restoring synced downloads...");
    SyncService.startAutoSync();
    unawaited(SyncService.restoreOnLogin());
    debugPrint("✅ Download sync restore queued");
  } catch (e) {
    debugPrint("❌ Download sync restore error: $e");
  }

  try {
    debugPrint("📲 Initializing Firebase Cloud Messaging...");
    final messaging = FirebaseMessaging.instance;
    final fcmToken = await messaging.getToken().timeout(
      const Duration(seconds: 8),
      onTimeout: () => null,
    );
    debugPrint("✅ FCM token: ${fcmToken?.substring(0, 20)}...");
    await messaging
        .subscribeToTopic('all_users')
        .timeout(const Duration(seconds: 5), onTimeout: () {});
    debugPrint("✅ Subscribed to 'all_users' topic");
  } catch (e) {
    debugPrint("❌ FCM Init Error: $e");
  }

  debugPrint("🏁 Running App...");
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint("📲 Background FCM: ${message.messageId}");
  // Only process lesson-related notifications in background
  final payload = message.data['payload'] as String?;
  if (payload != null &&
      (payload.startsWith('open_lesson') || payload.startsWith('open_bible'))) {
    await NotificationHistoryService.addNotification(
      title: message.notification?.title ?? 'Sabbath School',
      body: message.notification?.body ?? '',
      payload: payload,
    );
  }
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _rootNavigatorKey =
      GlobalKey<NavigatorState>();
  StreamSubscription<String?>? _notificationTapSub;
  StreamSubscription<RemoteMessage>? _fcmForegroundSub;
  bool _isHandlingNotificationTap = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hydrateSavedLanguage();
    unawaited(_warmUpBibleVersionsInBackground());

    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    _fcmForegroundSub = FirebaseMessaging.onMessage.listen((message) {
      final payload = message.data['payload'] as String?;
      if (payload != null &&
          (payload.startsWith('open_lesson') ||
              payload.startsWith('open_bible'))) {
        unawaited(
          NotificationHistoryService.addNotification(
            title: message.notification?.title ?? 'Sabbath School',
            body: message.notification?.body ?? '',
            payload: payload,
          ),
        );
        // During Sabbath hours, only show Bible notifications (not promotional ones).
        final isBiblePayload = payload.startsWith('open_bible');
        if (!isBiblePayload && NotificationService.isSabbathHoursNow()) return;
        unawaited(
          NotificationService().showLocalNotification(
            id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
            title: message.notification?.title ?? 'Sabbath School',
            body: message.notification?.body ?? '',
            payload: payload,
          ),
        );
      }
    });

    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final payload = message.data['payload'] as String?;
      _handleNotificationPayload(payload ?? 'open_app');
    });

    FirebaseMessaging.instance.getInitialMessage().then((message) {
      if (message != null) {
        final payload = message.data['payload'] as String?;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _handleNotificationPayload(payload ?? 'open_app');
        });
      }
    });

    _notificationTapSub = NotificationService().notificationTapStream.listen(
      _handleNotificationPayload,
    );

    // Listen for auth state changes to restore cloud data
    _setupAuthListener();

    // Trigger the "What's New" Dialog after the first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateChecker.checkAndShowUpdate(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationTapSub?.cancel();
    _fcmForegroundSub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  StreamSubscription<User?>? _authSub;

  void _setupAuthListener() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user != null) {
        unawaited(SyncService.restoreOnLogin(force: true));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(AppResumeStateService.clearPausedFlag());
      unawaited(
        NotificationService().resyncAllRemindersIfNotificationsAllowed(),
      );
      unawaited(SyncService.restoreOnLogin());
      return;
    }

    if (state == AppLifecycleState.paused) {
      unawaited(AppResumeStateService.markPaused());
      unawaited(SyncService.syncNow());
      return;
    }
  }

  Future<void> _hydrateSavedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lang = (prefs.getString('app_language') ?? 'en').trim();
      if (lang == 'en' || lang == 'sw') {
        ref.read(languageProvider.notifier).state = lang;
      }
    } catch (e) {
      debugPrint("Language hydration error: $e");
    }
  }

  Future<void> _warmUpBibleVersionsInBackground() async {
    const warmupKey = 'bible_versions_background_warmup_complete_v1';
    try {
      await Future.delayed(const Duration(seconds: 3));
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(warmupKey) == true) return;

      debugPrint("📖 Warming up Bible versions in background...");
      await BibleApiService().warmUpAllVersions();
      await prefs.setBool(warmupKey, true);
      debugPrint("✅ Bible versions warmed up");
    } catch (e) {
      debugPrint("❌ Bible version warmup error: $e");
    }
  }

  Future<void> _openTodayLessonFromReminderTap() async {
    if (_isHandlingNotificationTap) return;
    _isHandlingNotificationTap = true;

    try {
      final quarterlies = await ref.read(quarterlyListProvider.future);
      if (quarterlies.isEmpty) return;

      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);
      final DateFormat dateFormat = DateFormat("dd/MM/yyyy");
      final match = await _findLessonForDateAcrossQuarterlies(
        quarterlies,
        today,
        dateFormat,
      );

      final navigator = _rootNavigatorKey.currentState;
      if (navigator == null) return;

      if (match == null) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const MainNavigation(initialIndex: 3),
          ),
          (route) => false,
        );
        return;
      }

      final currentQuarterly = match.quarterly;
      final matchedLesson = match.lesson;
      final DateTime lessonStart = dateFormat.parse(matchedLesson.startDate);
      final int dayDifference = today.difference(lessonStart).inDays;
      int dayIndex = dayDifference + 1;
      if (dayIndex < 1) dayIndex = 1;
      if (dayIndex > 7) dayIndex = 7;
      final String dayString = dayIndex.toString().padLeft(2, '0');

      String cleanQId = currentQuarterly.id.replaceAll('quarterlies/', '');
      if (!cleanQId.startsWith('en/') && !cleanQId.startsWith('sw/')) {
        final lang = ref.read(languageProvider);
        cleanQId = "$lang/$cleanQId";
      }

      String lessonIndex = matchedLesson.id;
      if (lessonIndex.contains('/')) {
        lessonIndex = lessonIndex.split('/').last;
      }

      final targetReadId = "$cleanQId/$lessonIndex/$dayString";

      navigator.pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => MainNavigation(
            initialIndex: 3,
            initialLessonIndex: targetReadId,
            initialLessonTitle: matchedLesson.title,
          ),
        ),
        (route) => false,
      );
    } catch (e) {
      debugPrint("Reminder navigation error: $e");
      final navigator = _rootNavigatorKey.currentState;
      if (navigator != null) {
        navigator.pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => const MainNavigation(initialIndex: 0),
          ),
          (route) => false,
        );
      }
    } finally {
      _isHandlingNotificationTap = false;
    }
  }

  Future<_ReminderLessonMatch?> _findLessonForDateAcrossQuarterlies(
    List<Quarterly> quarterlies,
    DateTime targetDate,
    DateFormat dateFormat,
  ) async {
    final prioritized = _prioritizedDailyLessonQuarterlies(quarterlies);
    final results = await Future.wait(
      prioritized.map((quarterly) async {
        try {
          final lessons = await ref.read(
            lessonListProvider(quarterly.id).future,
          );
          final lesson = _findLessonForDate(lessons, targetDate, dateFormat);
          if (lesson == null) return null;
          return _ReminderLessonMatch(quarterly: quarterly, lesson: lesson);
        } catch (e) {
          debugPrint('Reminder tap skipped quarterly ${quarterly.id}: $e');
          return null;
        }
      }),
    );
    for (final match in results) {
      if (match != null) return match;
    }
    return null;
  }

  Lesson? _findLessonForDate(
    List<Lesson> lessons,
    DateTime targetDate,
    DateFormat dateFormat,
  ) {
    for (final lesson in lessons) {
      try {
        final DateTime start = dateFormat.parse(lesson.startDate);
        final DateTime end = dateFormat.parse(lesson.endDate);
        if ((targetDate.isAtSameMomentAs(start) || targetDate.isAfter(start)) &&
            (targetDate.isAtSameMomentAs(end) || targetDate.isBefore(end))) {
          return lesson;
        }
      } catch (e) {
        debugPrint(
          "Reminder lesson date parse failed for '${lesson.startDate}'/'${lesson.endDate}': $e",
        );
      }
    }
    return null;
  }

  List<Quarterly> _prioritizedDailyLessonQuarterlies(
    List<Quarterly> quarterlies,
  ) {
    final standardAdult = <Quarterly>[];
    final others = <Quarterly>[];
    for (final quarterly in quarterlies) {
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(_quarterlySlug(quarterly.id))) {
        standardAdult.add(quarterly);
      } else {
        others.add(quarterly);
      }
    }
    return [...standardAdult, ...others];
  }

  String _quarterlySlug(String quarterlyId) {
    final clean = quarterlyId.replaceAll('quarterlies/', '').trim();
    if (clean.contains('/')) return clean.split('/').last;
    return clean;
  }

  void _openLessonFromNotificationPayload(String lessonIndex, String title) {
    final navigator = _rootNavigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => MainNavigation(
          initialIndex: 3,
          initialLessonIndex: lessonIndex,
          initialLessonTitle: title,
        ),
      ),
      (route) => false,
    );
  }

  void _openSabbathBibleVerseFromReminderTap(String reference) {
    final navigator = _rootNavigatorKey.currentState;
    if (navigator == null) return;

    final parsed = BibleReferenceParser.parse(
      reference,
      BibleReferenceParser.resolveBookId,
    );
    if (parsed.isEmpty) {
      _openAppHome();
      return;
    }

    final String bookId = (parsed['bookId'] ?? '').toString();
    final int chapter = parsed['chapter'] is int
        ? parsed['chapter'] as int
        : int.tryParse('${parsed['chapter']}') ?? 1;
    final String fullName = (parsed['fullName'] ?? bookId).toString();
    final String verseString = (parsed['verseString'] ?? '').toString();

    if (bookId.isEmpty || chapter <= 0) {
      _openAppHome();
      return;
    }

    final int? targetVerse = _extractFirstVerse(verseString);

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => MainNavigation(
          initialIndex: 4,
          initialBibleChapterId: "$bookId.$chapter",
          initialBibleReference: "$fullName $chapter",
          initialBibleTargetVerse: targetVerse,
        ),
      ),
      (route) => false,
    );
  }

  int? _extractFirstVerse(String verseString) {
    final trimmed = verseString.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'\d+').firstMatch(trimmed);
    if (match == null) return null;
    return int.tryParse(match.group(0)!);
  }

  void _handleNotificationPayload(String? payload) {
    final lessonPayload = NotificationService.parseLessonPayload(payload);
    if (lessonPayload != null) {
      unawaited(
        NotificationHistoryService.addNotification(
          title: lessonPayload.lessonTitle,
          body: 'Tap to continue reading',
          payload: payload,
        ),
      );
      unawaited(NotificationHistoryService.markReadByPayload(payload!));
      _openLessonFromNotificationPayload(
        lessonPayload.lessonIndex,
        lessonPayload.lessonTitle,
      );
      return;
    }

    final bibleReference = NotificationService.parseBiblePayload(payload);
    if (bibleReference != null) {
      unawaited(
        NotificationHistoryService.addNotification(
          title: 'Happy Sabbath',
          body: bibleReference,
          payload: payload,
        ),
      );
      unawaited(NotificationHistoryService.markReadByPayload(payload!));
      _openSabbathBibleVerseFromReminderTap(bibleReference);
      return;
    }

    if (payload == 'open_app') {
      _openAppHome();
      return;
    }
    if (payload == null || payload.isEmpty || payload == 'open_today_lesson') {
      unawaited(
        NotificationHistoryService.addNotification(
          title: 'Sabbath School',
          body: "Daily lesson study reminder",
          payload: payload,
        ),
      );
      unawaited(NotificationHistoryService.markReadByPayload(payload ?? ''));
      _openTodayLessonFromReminderTap();
    }
  }

  void _openAppHome() {
    final navigator = _rootNavigatorKey.currentState;
    if (navigator == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainNavigation(initialIndex: 0)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Watch the smart theme provider
    final themeMode = ref.watch(themeProvider);
    final isWarm = ref.watch(isWarmProvider);
    ref.watch(keepScreenOnProvider);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Advent Study Hub',
      navigatorKey: _rootNavigatorKey,

      // Firebase Analytics tracking
      navigatorObservers: [
        FirebaseAnalyticsObserver(analytics: FirebaseAnalytics.instance),
      ],

      // LIGHT THEME
      theme: AppTheme.light(),

      // DARK THEME (or warm if selected)
      darkTheme: isWarm ? AppTheme.warm() : AppTheme.dark(),

      themeMode: themeMode,
      home: const SplashScreen(),
    );
  }
}

class _ReminderLessonMatch {
  final Quarterly quarterly;
  final Lesson lesson;

  const _ReminderLessonMatch({required this.quarterly, required this.lesson});
}
