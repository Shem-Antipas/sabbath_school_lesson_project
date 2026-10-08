import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:intl/intl.dart'; // ✅ Added for Date Logic
import 'dart:async';
import 'dart:convert';
import 'dart:ui';

// --- SERVICES & PROVIDERS ---
import '../services/daily_verse_service.dart';
import '../services/greeting_service.dart';
import '../services/notification_service.dart';
import '../services/notification_history_service.dart';
import '../services/streak_achievements_service.dart';
import '../providers/data_providers.dart';
import '../providers/app_refresh_providers.dart';
import '../providers/hymnal_provider.dart';
import '../models/book_meta.dart';
import '../models/lesson.dart';
import '../models/quarterly.dart';

// --- SCREENS ---
import 'settings_screen.dart';
import 'bible_screen.dart';
import 'bible_reader_screen.dart';
import 'main_navigation.dart';
import 'egw_book_detail_screen.dart';
import 'egw_library_screen.dart';
import 'home_screen.dart';
import 'hymnal_screen.dart';
import 'lesson_list_screen.dart';
import 'devotionals_library_screen.dart';
import 'donate_screen.dart'; // ✅ NEW: Import Donate Screen
import 'reader_screen.dart'; // ✅ NEW: Import Reader Screen (Ensure filename matches)
import 'alive_in_jesus_screen.dart'; // ✅ Add this import
import 'alive_in_jesus_reader_screen.dart';
import 'mission_quarterly_library_screen.dart';
import 'downloads_screen.dart';
import '../utils/egw_cover_resolver.dart';
import '../utils/special_quarterly_selector.dart';
import '../utils/bible_reference_parser.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/app_transitions.dart';
import '../widgets/app_ui.dart';
import '../widgets/reading_streak_card.dart';
import '../widgets/streak_achievement_sheet.dart';

// --- WIDGETS ---
import 'package:sda_lesson_app/widgets/simple_error_view.dart';

class _ContinueReadingSnapshot {
  final BookMeta book;
  final int chapterIndex;
  final int scrollIndex;
  final double progress;
  final int lastReadAt;

  const _ContinueReadingSnapshot({
    required this.book,
    required this.chapterIndex,
    required this.scrollIndex,
    required this.progress,
    required this.lastReadAt,
  });
}

class _BibleContinueReadingSnapshot {
  final String chapterId;
  final String reference;
  final int lastReadAt;

  const _BibleContinueReadingSnapshot({
    required this.chapterId,
    required this.reference,
    required this.lastReadAt,
  });
}

final _continueReadingProvider = FutureProvider<_ContinueReadingSnapshot?>((
  ref,
) async {
  ref.watch(readingActivityProvider);

  final prefs = await SharedPreferences.getInstance();
  final cacheBox = await Hive.openBox('devotionals_cache');
  final raw = cacheBox.get('egw_library_books_en_v1');
  if (raw == null) return null;

  List<dynamic> decoded = [];
  if (raw is String) {
    final parsed = jsonDecode(raw);
    if (parsed is List) decoded = parsed;
  } else if (raw is List) {
    decoded = raw;
  }

  final books = decoded
      .whereType<Map>()
      .map((item) {
        final json = Map<String, dynamic>.from(item);
        final code = (json['code'] ?? '').toString();
        final id = (json['book_id'] ?? json['id'] ?? '').toString();
        return BookMeta(
          id: id,
          title: (json['title'] ?? 'EGW Book').toString(),
          author: 'Ellen G. White',
          coverImage: EgwCoverResolver.resolve(bookId: id, code: code),
          filePath: '',
          tags: [code],
        );
      })
      .where((book) => book.id.isNotEmpty)
      .toList();

  if (books.isEmpty) return null;

  final candidates = <_ContinueReadingSnapshot>[];

  for (final book in books) {
    final chapter = prefs.getInt('last_read_chapter_${book.id}');
    final scroll = prefs.getInt('last_read_scroll_${book.id}');
    if (chapter != null || scroll != null) {
      final chapterIndex = chapter ?? 0;
      final scrollIndex = scroll ?? 0;
      final progress = ((chapterIndex + 1) / 90).clamp(0.05, 0.95);
      final lastReadAt = prefs.getInt('last_read_at_${book.id}') ?? 0;
      candidates.add(
        _ContinueReadingSnapshot(
          book: book,
          chapterIndex: chapterIndex,
          scrollIndex: scrollIndex,
          progress: progress,
          lastReadAt: lastReadAt,
        ),
      );
    }
  }

  candidates.sort((a, b) {
    final recent = b.lastReadAt.compareTo(a.lastReadAt);
    if (recent != 0) return recent;
    return b.progress.compareTo(a.progress);
  });
  return candidates.isEmpty ? null : candidates.first;
});

final _bibleContinueReadingProvider =
    FutureProvider<_BibleContinueReadingSnapshot?>((ref) async {
      final prefs = await SharedPreferences.getInstance();
      final chapterId = prefs.getString('last_read_bible_chapter_');
      if (chapterId == null || chapterId.isEmpty) return null;
      final at = prefs.getInt('last_read_bible_at_') ?? 0;

      final parts = chapterId.split('.');
      final bookAbbr = parts.isNotEmpty ? parts[0] : '';
      final chapterNum = parts.length > 1 ? parts[1] : '';
      final displayBook = bookAbbr.length <= 3
          ? bookAbbr[0].toUpperCase() + bookAbbr.substring(1).toLowerCase()
          : bookAbbr;
      final reference = chapterNum.isEmpty
          ? displayBook
          : '$displayBook $chapterNum';

      return _BibleContinueReadingSnapshot(
        chapterId: chapterId,
        reference: reference,
        lastReadAt: at,
      );
    });

final _dashboardActiveAdultQuarterlyProvider =
    FutureProvider.autoDispose<Quarterly?>((ref) async {
      final quarterlies = await ref.watch(quarterlyListProvider.future);
      final standardAdultQuarterlies = quarterlies
          .where(_dashboardIsStandardAdultQuarterly)
          .toList();
      final dateFormat = DateFormat('dd/MM/yyyy');
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      for (final quarterly in standardAdultQuarterlies) {
        try {
          final lessons = await ref
              .read(lessonListProvider(quarterly.id).future)
              .timeout(const Duration(seconds: 5));
          if (_dashboardFindLessonForDate(lessons, today, dateFormat) != null) {
            return quarterly;
          }
        } catch (e) {
          debugPrint('Dashboard hero skipped quarterly ${quarterly.id}: $e');
        }
      }

      return _dashboardCalendarAdultQuarterly(standardAdultQuarterlies) ??
          (standardAdultQuarterlies.isNotEmpty
              ? standardAdultQuarterlies.first
              : null);
    });

final _dashboardActiveSpecialQuarterlyProvider = FutureProvider.autoDispose
    .family<Quarterly?, String>((ref, kind) async {
      final quarterlies = await ref.watch(quarterlyListProvider.future);
      List<Quarterly> youthQuarterlies = const <Quarterly>[];
      try {
        youthQuarterlies = await ref
            .watch(aliveInJesusResourcesProvider.future)
            .timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Dashboard special hero youth feed skipped: $e');
      }
      final combinedQuarterlies = <Quarterly>[
        ...quarterlies,
        ...youthQuarterlies,
      ];
      final candidates = combinedQuarterlies
          .where((quarterly) => specialQuarterlyMatches(quarterly, kind))
          .toList();
      if (candidates.isEmpty) return null;

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final dateFormat = DateFormat('dd/MM/yyyy');

      for (final quarterly in candidates) {
        try {
          final lessons = await ref
              .watch(lessonListProvider(quarterly.id).future)
              .timeout(const Duration(seconds: 5));
          if (_dashboardFindLessonForDate(lessons, today, dateFormat) != null) {
            return quarterly;
          }
        } catch (e) {
          debugPrint(
            'Dashboard special hero skipped quarterly ${quarterly.id}: $e',
          );
        }
      }

      return selectBestSpecialQuarterly(candidates, kind) ?? candidates.first;
    });

bool _dashboardIsStandardAdultQuarterly(Quarterly quarterly) {
  return RegExp(
    r'^\d{4}-\d{2}$',
  ).hasMatch(_dashboardQuarterlySlug(quarterly.id));
}

String _dashboardQuarterlySlug(String quarterlyId) {
  final clean = quarterlyId.replaceAll('quarterlies/', '').trim();
  if (clean.contains('/')) return clean.split('/').last;
  return clean;
}

Quarterly? _dashboardCalendarAdultQuarterly(List<Quarterly> quarterlies) {
  final now = DateTime.now();
  final currentQuarter = ((now.month - 1) ~/ 3) + 1;
  final currentSlug =
      '${now.year}-${currentQuarter.toString().padLeft(2, '0')}';

  for (final quarterly in quarterlies) {
    if (_dashboardQuarterlySlug(quarterly.id) == currentSlug) {
      return quarterly;
    }
  }

  return null;
}

Lesson? _dashboardFindLessonForDate(
  List<Lesson> lessons,
  DateTime targetDate,
  DateFormat dateFormat,
) {
  for (final lesson in lessons) {
    try {
      final start = dateFormat.parse(lesson.startDate);
      final end = dateFormat.parse(lesson.endDate);
      if ((targetDate.isAtSameMomentAs(start) || targetDate.isAfter(start)) &&
          (targetDate.isAtSameMomentAs(end) || targetDate.isBefore(end))) {
        return lesson;
      }
    } catch (_) {
      // Some resources do not expose standard date ranges.
    }
  }
  return null;
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  // 1. Initialize with a default value (so UI isn't empty on startup)
  DailyVerse _todayVerse = const DailyVerse(
    text: "Loading verse...",
    reference: "",
  );
  bool _dailyVerseBookmarked = false;

  bool _isLessonLoading = false;
  DateTime _now = DateTime.now();
  Timer? _clockTicker;
  Timer? _heroAutoTimer;
  late final ScrollController _dashboardScrollController = ScrollController(
    keepScrollOffset: false,
  );
  late final PageController _heroPageController = PageController(
    viewportFraction: 0.91,
  );
  StreamSubscription<List<StreakAchievement>>? _achievementSub;

  @override
  void initState() {
    super.initState();
    _clockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
      }
    });

    _achievementSub = ReadingActivityBus.achievementStream.listen((
      achievements,
    ) {
      if (!mounted || achievements.isEmpty) return;
      for (final achievement in achievements) {
        StreakAchievementSheet.show(context, achievement);
      }
    });

    // 2. FETCH DATA AFTER FRAME LOADS
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _ensureDefaultReminderPermission();
      if (mounted) await _checkAndShowSabbathPopup();
      _refreshUser();

      // ✅ FIX: Just call getTodayVerse(). It handles init() automatically now.
      final verse = await DailyVerseService.getTodayVerse();

      if (mounted) {
        final prefs = await SharedPreferences.getInstance();
        final bookmarked =
            prefs.getBool(_dailyVerseBookmarkKey(verse)) ?? false;
        setState(() {
          _todayVerse = verse;
          _dailyVerseBookmarked = bookmarked;
        });
      }
    });
  }

  Future<void> _ensureDefaultReminderPermission() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final notificationService = NotificationService();
      final hasAsked =
          prefs.getBool('notification_permission_prompted') ?? false;

      if (await notificationService.areNotificationsAllowed()) {
        await notificationService.resyncAllRemindersIfNotificationsAllowed();
        return;
      }

      if (!hasAsked) {
        final granted = await notificationService
            .requestNotificationPermissionOnly();
        await prefs.setBool('notification_permission_prompted', true);
        if (granted) {
          await notificationService.resyncAllRemindersIfNotificationsAllowed();
        }
      } else {
        debugPrint(
          'Notifications are not allowed. Enable them in Android app settings '
          'to receive Daily Lesson and Sabbath reminders.',
        );
      }
    } catch (e) {
      debugPrint("Notification permission bootstrap error: $e");
    }
  }

  @override
  void dispose() {
    _clockTicker?.cancel();
    _heroAutoTimer?.cancel();
    _achievementSub?.cancel();
    _dashboardScrollController.dispose();
    _heroPageController.dispose();
    super.dispose();
  }

  // ✅ 2. NAVIGATION LOGIC (Uses _isLessonLoading)
  Future<void> _handleIntelligentLessonNavigation(
    BuildContext context,
    dynamic quarterly, {
    String? heroTag,
  }) async {
    // Start Loading
    setState(() => _isLessonLoading = true);

    try {
      final lessons = await ref.read(lessonListProvider(quarterly.id).future);

      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);
      final DateFormat dateFormat = DateFormat("dd/MM/yyyy");

      dynamic matchedLesson;

      for (var lesson in lessons) {
        try {
          final DateTime start = dateFormat.parse(lesson.startDate);
          final DateTime end = dateFormat.parse(lesson.endDate);

          if ((today.isAtSameMomentAs(start) || today.isAfter(start)) &&
              (today.isAtSameMomentAs(end) || today.isBefore(end))) {
            matchedLesson = lesson;
            break;
          }
        } catch (e) {
          debugPrint("Date Parsing Error: $e");
        }
      }

      String? targetReadId;
      String? targetTitle;

      if (matchedLesson != null) {
        final DateTime lessonStart = dateFormat.parse(matchedLesson.startDate);
        final int dayDifference = today.difference(lessonStart).inDays;

        int dayIndex = dayDifference + 1;
        if (dayIndex < 1) dayIndex = 1;
        if (dayIndex > 7) dayIndex = 7;

        final String dayString = dayIndex.toString().padLeft(2, '0');

        // Clean URL Logic
        String cleanQId = quarterly.id.replaceAll('quarterlies/', '');
        if (!cleanQId.startsWith('en/') && !cleanQId.startsWith('sw/')) {
          final lang = ref.read(languageProvider);
          cleanQId = "$lang/$cleanQId";
        }

        String lessonIndex = matchedLesson.id;
        if (lessonIndex.contains('/')) {
          lessonIndex = lessonIndex.split('/').last;
        }

        targetReadId = "$cleanQId/$lessonIndex/$dayString";
        targetTitle = matchedLesson.title;
      }

      // Stop Loading BEFORE navigation
      if (mounted) setState(() => _isLessonLoading = false);

      if (context.mounted) {
        if (targetReadId != null) {
          Navigator.push(
            context,
            AppTransitions.slideUp(
              ReaderScreen(
                lessonIndex: targetReadId!,
                lessonTitle: targetTitle!,
                heroTag: heroTag,
              ),
            ),
          );
        } else {
          // Fallback to list
          Navigator.push(
            context,
            AppTransitions.slideUp(
              LessonListScreen(
                quarterlyId: quarterly.id,
                quarterlyTitle: quarterly.title,
              ),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint("Nav Error: $e");
      if (mounted) setState(() => _isLessonLoading = false);

      // Fallback on error
      if (context.mounted) {
        Navigator.push(
          context,
          AppTransitions.slideUp(
            LessonListScreen(
              quarterlyId: quarterly.id,
              quarterlyTitle: quarterly.title,
            ),
          ),
        );
      }
    }
  }

  // Crash-proof user refresh
  Future<void> _refreshUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      try {
        await user.reload();
      } catch (e) {
        debugPrint("User reload warning (ignored): $e");
      }
      if (mounted) setState(() {});
    }
  }

  // ---------------------------------------------------------------------------
  // SABBATH POPUP LOGIC
  // ---------------------------------------------------------------------------
  Future<void> _checkAndShowSabbathPopup() async {
    if (!GreetingService.isSabbathTime()) return;

    final now = DateTime.now();

    final prefs = await SharedPreferences.getInstance();
    const String sabbathKey = 'sabbath_last_shown_time';
    final int? lastShownMillis = prefs.getInt(sabbathKey);

    bool shouldShow = false;

    if (lastShownMillis == null) {
      shouldShow = true;
    } else {
      final lastShownDate = DateTime.fromMillisecondsSinceEpoch(
        lastShownMillis,
      );
      final difference = now.difference(lastShownDate);

      if (difference.inHours >= 3) {
        shouldShow = true;
      }
    }

    if (shouldShow && mounted) {
      await prefs.setInt(sabbathKey, now.millisecondsSinceEpoch);
      _showSabbathDialog();
    }
  }

  Duration _timeUntilNextSabbathStart(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final int daysUntilFriday = (DateTime.friday - now.weekday + 7) % 7;
    DateTime nextStart = today.add(Duration(days: daysUntilFriday));
    nextStart = DateTime(
      nextStart.year,
      nextStart.month,
      nextStart.day,
      18,
      30,
    );

    if (!nextStart.isAfter(now)) {
      nextStart = nextStart.add(const Duration(days: 7));
    }

    return nextStart.difference(now);
  }

  Widget _buildSabbathCountdownCard(BuildContext context, bool isDark) {
    final appColors = Theme.of(context).extension<AppColors>();
    final bool isSabbathNow = GreetingService.isSabbathTime();
    final end = GreetingService.sabbathEnd(_now);

    late final String title;
    late final String subtitle;
    late final String countText;
    late final IconData icon;

    if (isSabbathNow) {
      final remaining = end.difference(_now);
      final hours = remaining.inHours;
      final mins = remaining.inMinutes.remainder(60);
      title = "Sabbath In Progress";
      subtitle = "Friday 6:30 PM - Saturday 6:40 PM";
      countText = "${hours}h ${mins}m left";
      icon = Icons.nightlight_round;
    } else {
      final left = _timeUntilNextSabbathStart(_now);
      final days = left.inDays;
      final hours = left.inHours.remainder(24);
      final mins = left.inMinutes.remainder(60);
      title = "Countdown to Sabbath";
      subtitle = "Starts Friday 6:30 PM";
      countText =
          "${days}d ${hours.toString().padLeft(2, '0')}h ${mins.toString().padLeft(2, '0')}m";
      icon = Icons.schedule;
    }

    final surfaceColor = isDark ? appColors!.surface : const Color(0xFFF4F7FC);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : appColors!.border;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : const Color(0xFFE5ECFF),
            ),
            child: Icon(
              icon,
              size: 21,
              color: isDark ? appColors!.accent : const Color(0xFF3453B8),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF17233C),
                        ),
                      ),
                    ),
                    if (isSabbathNow)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? appColors!.accent.withValues(alpha: 0.14)
                              : const Color(0xFFDDE9FF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          "Live",
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: isDark
                                ? appColors!.accent
                                : const Color(0xFF3559C7),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.white.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              countText,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: isDark ? Colors.white : const Color(0xFF243B79),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showSabbathDialog() {
    final appColors = Theme.of(context).extension<AppColors>();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        backgroundColor: Colors.transparent,
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 20),
              margin: const EdgeInsets.only(top: 15, right: 15),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFDAA520), width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 10,
                    offset: Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.wb_twilight, color: Color(0xFFDAA520), size: 50),
                  SizedBox(height: 15),
                  Text(
                    "Happy Sabbath!",
                    style: TextStyle(
                      color: appColors?.accent ?? const Color(0xFF06275C),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Serif',
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    "Remember the Sabbath day, to keep it holy. May you find rest and peace in His presence.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.black87,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 20),
                  Text(
                    "Exodus 20:8",
                    style: TextStyle(
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: Colors.black26, blurRadius: 5),
                    ],
                  ),
                  child: const Icon(Icons.close, color: Colors.white, size: 20),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // GREETING LOGIC
  // ---------------------------------------------------------------------------
  String _getGreeting(User? user) {
    final hour = DateTime.now().hour;
    String timeGreeting;

    if (hour < 12) {
      timeGreeting = "Good Morning";
    } else if (hour < 17) {
      timeGreeting = "Good Afternoon";
    } else {
      timeGreeting = "Good Evening";
    }

    if (user != null &&
        user.displayName != null &&
        user.displayName!.isNotEmpty) {
      final firstName = user.displayName!.split(' ')[0];
      return "$timeGreeting, $firstName";
    }

    return timeGreeting;
  }

  @override
  Widget build(BuildContext context) {
    final todayVerse = _todayVerse;
    final asyncQuarterlies = ref.watch(quarterlyListProvider);
    final aliveInJesusAsync = ref.watch(aliveInJesusResourcesProvider);
    final downloadSummaryAsync = ref.watch(downloadsSummaryProvider);
    final dailyHymnAsync = ref.watch(dailyHymnProvider);
    final continueReadingAsync = ref.watch(_continueReadingProvider);
    final bibleContinueReadingAsync = ref.watch(_bibleContinueReadingProvider);
    final activeAdultQuarterly = ref
        .watch(_dashboardActiveAdultQuarterlyProvider)
        .valueOrNull;
    final activeInverseQuarterly = ref
        .watch(_dashboardActiveSpecialQuarterlyProvider('inverse'))
        .valueOrNull;
    final cornerstoneQuarterly = ref
        .watch(_dashboardActiveSpecialQuarterlyProvider('cornerstone'))
        .valueOrNull;
    final realtimeQuarterly = ref
        .watch(_dashboardActiveSpecialQuarterlyProvider('realtime'))
        .valueOrNull;
    final audioState = ref.watch(audioProvider);
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final isDark = theme.brightness == Brightness.dark;
    final backgroundColor = appColors!.background;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    appColors.background,
                    appColors.surface,
                    appColors.background,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          CustomScrollView(
            controller: _dashboardScrollController,
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 136, 20, 120),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    StaggeredListItem(
                      index: 0,
                      child: _buildHeroStudySection(
                        context,
                        asyncQuarterlies,
                        aliveInJesusAsync,
                        activeAdultQuarterly,
                        activeInverseQuarterly: activeInverseQuarterly,
                        cornerstoneQuarterly: cornerstoneQuarterly,
                        realtimeQuarterly: realtimeQuarterly,
                      ),
                    ),
                    const SizedBox(height: 18),
                    StaggeredListItem(
                      index: 1,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildPremiumVerseCard(context, todayVerse),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _buildPremiumSabbathCountdown(context),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    StaggeredListItem(
                      index: 2,
                      child: const _PremiumSectionTitle(
                        title: 'This Week\'s Journey',
                      ),
                    ),
                    const SizedBox(height: 12),
                    StaggeredListItem(
                      index: 3,
                      child: _buildContinueReadingCard(
                        context,
                        continueReadingAsync,
                      ),
                    ),
                    const SizedBox(height: 24),
                    StaggeredListItem(
                      index: 4,
                      child: const _PremiumSectionTitle(
                        title: 'Today\'s Study',
                      ),
                    ),
                    const SizedBox(height: 12),
                    StaggeredListItem(
                      index: 5,
                      child: asyncQuarterlies.when(
                        data: (quarterlies) => _buildTodayStudyCard(
                          context,
                          activeAdultQuarterly ??
                              _findStandardAdultQuarterly(quarterlies),
                        ),
                        loading: () => _buildTodayStudyCard(context, null),
                        error: (_, __) => _buildTodayStudyCard(context, null),
                      ),
                    ),
                    const SizedBox(height: 24),
                    StaggeredListItem(
                      index: 6,
                      child: const _PremiumSectionTitle(title: 'Explore'),
                    ),
                    const SizedBox(height: 12),
                    StaggeredListItem(
                      index: 7,
                      child: _buildExploreCategories(context),
                    ),
                    const SizedBox(height: 24),
                    StaggeredListItem(
                      index: 8,
                      child: _buildDownloadsSummaryCard(
                        context,
                        downloadSummaryAsync,
                      ),
                    ),
                    const SizedBox(height: 24),
                    StaggeredListItem(
                      index: 9,
                      child: const _PremiumSectionTitle(title: 'Study Streak'),
                    ),
                    const SizedBox(height: 12),
                    StaggeredListItem(
                      index: 10,
                      child: const ReadingStreakCard(),
                    ),
                  ]),
                ),
              ),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _buildPinnedDashboardHeader(context, backgroundColor),
          ),
          if (audioState.currentHymn == null)
            Positioned(
              left: 18,
              right: 18,
              bottom: 14,
              child: SafeArea(
                top: false,
                child: _buildMiniAudioPlayer(
                  context,
                  dailyHymnAsync,
                  audioState,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPinnedDashboardHeader(BuildContext context, Color background) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background.withValues(alpha: isDark ? 0.88 : 0.92),
            border: Border(
              bottom: BorderSide(
                color: theme.colorScheme.outlineVariant.withValues(
                  alpha: isDark ? 0.12 : 0.36,
                ),
              ),
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: _buildPremiumGreetingHeader(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPremiumGreetingHeader(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snapshot) {
        final user = snapshot.data;
        final displayName = _firstName(user);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 520),
                curve: Curves.easeOutCubic,
                builder: (context, value, child) {
                  return Opacity(
                    opacity: value,
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - value)),
                      child: child,
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 400),
                      child: Text(
                        '${_timeGreeting()}, $displayName',
                        key: ValueKey('${_timeGreeting()}_$_now'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 28,
                          height: 1.08,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Continue growing in faith today.',
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.62,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            _NotificationBellButton(),
            const SizedBox(width: 8),
            _GlassIconButton(
              icon: Icons.settings_rounded,
              tooltip: 'Settings',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const SettingsScreen(),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeroStudySection(
    BuildContext context,
    AsyncValue<List<Quarterly>> adultAsync,
    AsyncValue<List<Quarterly>> youthAsync,
    Quarterly? activeAdultQuarterly, {
    Quarterly? activeInverseQuarterly,
    Quarterly? cornerstoneQuarterly,
    Quarterly? realtimeQuarterly,
  }) {
    final adultItems = adultAsync.valueOrNull ?? const <Quarterly>[];
    final youthItems = youthAsync.valueOrNull ?? const <Quarterly>[];
    final isRefreshingCachedData =
        (adultAsync.isLoading && adultAsync.hasValue) ||
        (youthAsync.isLoading && youthAsync.hasValue);

    if (isRefreshingCachedData) {
      return _buildHeroSkeleton(context);
    }

    if (adultItems.isNotEmpty || youthItems.isNotEmpty) {
      return _buildHeroLessonSlider(
        context,
        adultItems,
        youthItems,
        activeAdultQuarterly: activeAdultQuarterly,
        activeInverseQuarterly: activeInverseQuarterly,
        cornerstoneQuarterly: cornerstoneQuarterly,
        realtimeQuarterly: realtimeQuarterly,
      );
    }

    if (adultAsync.isLoading || youthAsync.isLoading) {
      return _buildHeroSkeleton(context);
    }

    return _buildHeroLessonSlider(
      context,
      adultItems,
      youthItems,
      activeAdultQuarterly: activeAdultQuarterly,
      activeInverseQuarterly: activeInverseQuarterly,
      cornerstoneQuarterly: cornerstoneQuarterly,
      realtimeQuarterly: realtimeQuarterly,
      offlineFallback: adultItems.isEmpty && youthItems.isEmpty,
    );
  }

  void _showNetworkRequiredSheet(BuildContext context, String resourceTitle) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appColors = theme.extension<AppColors>();

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: isDark ? appColors!.background : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [appColors!.accent, appColors.accent],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: appColors.accent.withValues(alpha: 0.24),
                      blurRadius: 24,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '$resourceTitle needs a connection',
                style: GoogleFonts.poppins(
                  fontSize: 21,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'This lesson is not available offline yet. Connect to the internet and try again so Advent Study Hub can load the current resource instead of guessing.',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  height: 1.45,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      child: const Text('Not now'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                      style: FilledButton.styleFrom(
                        backgroundColor: appColors!.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeroLessonSlider(
    BuildContext context,
    List<dynamic> adultQuarterlies,
    List<dynamic> youthQuarterlies, {
    Quarterly? activeAdultQuarterly,
    Quarterly? activeInverseQuarterly,
    Quarterly? cornerstoneQuarterly,
    Quarterly? realtimeQuarterly,
    bool offlineFallback = false,
  }) {
    final features = _heroStudyFeatures(
      context,
      adultQuarterlies,
      youthQuarterlies,
      activeAdultQuarterly: activeAdultQuarterly,
      activeInverseQuarterly: activeInverseQuarterly,
      cornerstoneQuarterly: cornerstoneQuarterly,
      realtimeQuarterly: realtimeQuarterly,
    );
    _syncHeroAutoSlide(offlineFallback ? 0 : features.length);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 22 * (1 - value)),
            child: child,
          ),
        );
      },
      child: SizedBox(
        height: 306,
        child: PageView.builder(
          controller: _heroPageController,
          clipBehavior: Clip.none,
          physics: const BouncingScrollPhysics(),
          itemCount: features.length,
          itemBuilder: (context, index) {
            return Padding(
              padding: EdgeInsets.only(
                right: index == features.length - 1 ? 0 : 14,
              ),
              child: _buildHeroFeatureCard(context, features[index]),
            );
          },
        ),
      ),
    );
  }

  List<_HeroStudyFeature> _heroStudyFeatures(
    BuildContext context,
    List<dynamic> adultQuarterlies,
    List<dynamic> youthQuarterlies, {
    Quarterly? activeAdultQuarterly,
    Quarterly? activeInverseQuarterly,
    Quarterly? cornerstoneQuarterly,
    Quarterly? realtimeQuarterly,
  }) {
    final appColors = Theme.of(context).extension<AppColors>();
    final adult =
        activeAdultQuarterly ?? _findStandardAdultQuarterly(adultQuarterlies);
    final combinedQuarterlies = <dynamic>[
      ...adultQuarterlies,
      ...youthQuarterlies,
    ];
    final adultCandidates = adultQuarterlies
        .whereType<Quarterly>()
        .where((quarterly) => specialQuarterlyMatches(quarterly, 'inverse'))
        .toList();
    final combinedCandidates = combinedQuarterlies
        .whereType<Quarterly>()
        .where((quarterly) => specialQuarterlyMatches(quarterly, 'cornerstone'))
        .toList();
    final realtimeCandidates = combinedQuarterlies
        .whereType<Quarterly>()
        .where((quarterly) => specialQuarterlyMatches(quarterly, 'realtime'))
        .toList();
    final inverse =
        activeInverseQuarterly ??
        selectBestSpecialQuarterly(adultCandidates, 'inverse') ??
        (adultCandidates.isNotEmpty ? adultCandidates.first : null);
    final cornerstone =
        cornerstoneQuarterly ??
        selectBestSpecialQuarterly(combinedCandidates, 'cornerstone') ??
        (combinedCandidates.isNotEmpty ? combinedCandidates.first : null);
    final realtime =
        realtimeQuarterly ??
        selectBestSpecialQuarterly(realtimeCandidates, 'realtime') ??
        (realtimeCandidates.isNotEmpty ? realtimeCandidates.first : null);
    final progress = _currentLessonWeekProgress();

    return [
      _HeroStudyFeature(
        label: 'Adult Lesson',
        title: _quarterlyTitle(adult, 'Growing in a Relationship with God'),
        subtitle: 'Deepen your connection with God through daily study.',
        cta: 'Continue Lesson',
        imageUrl: _quarterlyCover(adult),
        imageAsset: 'assets/Images/lesson.png',
        fallbackIcon: Icons.menu_book_rounded,
        gradient: [Color(0xFF12385C), appColors!.accent],
        progress: progress,
        onTap: adult == null
            ? () => _showNetworkRequiredSheet(context, 'Adult Lesson')
            : () => _handleIntelligentLessonNavigation(
                context,
                adult,
                heroTag: 'lesson-cover-Adult Lesson',
              ),
      ),
      _HeroStudyFeature(
        label: 'InVerse Lesson',
        title: _quarterlyTitle(inverse, 'InVerse & Young Adult'),
        subtitle: 'A reflective study path for young adults.',
        cta: 'Open InVerse',
        imageUrl: _quarterlyCover(inverse),
        imageAsset: 'assets/Images/lesson.png',
        fallbackIcon: Icons.menu_book_rounded,
        gradient: const [Color(0xFF4D2A7A), Color(0xFF4F8BFF)],
        progress: progress,
        onTap: inverse == null
            ? () => _showNetworkRequiredSheet(context, 'InVerse Lesson')
            : () => _handleIntelligentLessonNavigation(
                context,
                inverse,
                heroTag: 'lesson-cover-InVerse Lesson',
              ),
      ),
      _HeroStudyFeature(
        label: 'Cornerstone',
        title: _quarterlyTitle(cornerstone, 'Cornerstone Connections'),
        subtitle: 'Youth lessons for thoughtful Bible engagement.',
        cta: 'Study Cornerstone',
        imageUrl: _quarterlyCover(cornerstone),
        imageAsset: 'assets/Images/kids-&-youth.png',
        fallbackIcon: Icons.foundation_rounded,
        gradient: const [Color(0xFF743B32), Color(0xFFE19B4D)],
        progress: progress,
        onTap: cornerstone == null
            ? () => _showNetworkRequiredSheet(context, 'Cornerstone')
            : () => _handleYouthPdfLessonNavigation(context, cornerstone),
      ),
      _HeroStudyFeature(
        label: 'Real Time Faith',
        title: _quarterlyTitle(realtime, 'Real Time Faith'),
        subtitle: 'Practical faith conversations for today.',
        cta: 'Open Real Time',
        imageUrl: _quarterlyCover(realtime),
        imageAsset: 'assets/Images/kids-&-youth.png',
        fallbackIcon: Icons.bolt_rounded,
        gradient: const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        progress: progress,
        onTap: realtime == null
            ? () => _showNetworkRequiredSheet(context, 'Real Time Faith')
            : () => _handleYouthPdfLessonNavigation(context, realtime),
      ),
    ];
  }

  Future<void> _handleYouthPdfLessonNavigation(
    BuildContext context,
    dynamic quarterly,
  ) async {
    setState(() => _isLessonLoading = true);

    try {
      final lessons = await ref.read(lessonListProvider(quarterly.id).future);
      final matchedLesson =
          _currentLessonFromDates(lessons) ??
          (lessons.isNotEmpty ? lessons.first : null);

      if (mounted) setState(() => _isLessonLoading = false);

      if (!context.mounted) return;
      if (matchedLesson == null) {
        _openQuarterlyLessonList(context, quarterly);
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AliveInJesusReaderScreen(
            lessonId: _lessonOnlyIndex(quarterly, matchedLesson, 0),
            title: matchedLesson.title ?? _quarterlyTitle(quarterly, 'Lesson'),
          ),
        ),
      );
    } catch (e) {
      debugPrint("Youth PDF nav error: $e");
      if (mounted) setState(() => _isLessonLoading = false);
      if (context.mounted) _openQuarterlyLessonList(context, quarterly);
    }
  }

  dynamic _currentLessonFromDates(List<dynamic> lessons) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateFormat dateFormat = DateFormat("dd/MM/yyyy");

    for (final lesson in lessons) {
      try {
        final DateTime start = dateFormat.parse(lesson.startDate);
        final DateTime end = dateFormat.parse(lesson.endDate);
        if ((today.isAtSameMomentAs(start) || today.isAfter(start)) &&
            (today.isAtSameMomentAs(end) || today.isBefore(end))) {
          return lesson;
        }
      } catch (_) {
        // Keep scanning. Some resources do not provide date ranges.
      }
    }
    return null;
  }

  String _lessonOnlyIndex(dynamic quarterly, dynamic lesson, int index) {
    final lang = ref.read(languageProvider);
    final qid = _quarterlyId(quarterly).contains('/')
        ? _quarterlyId(quarterly).split('/').last
        : _quarterlyId(quarterly);
    final rawLessonId = (lesson.id ?? '${index + 1}').toString();
    final lessonId = rawLessonId.contains('/')
        ? rawLessonId.split('/').last
        : rawLessonId;
    return '$lang/$qid/${lessonId.padLeft(2, '0')}';
  }

  void _syncHeroAutoSlide(int count) {
    _heroAutoTimer?.cancel();
    _heroAutoTimer = null;
  }

  double _currentLessonWeekProgress() {
    final weekday = DateTime.now().weekday;
    final sabbathBasedDay = switch (weekday) {
      DateTime.saturday => 1,
      DateTime.sunday => 2,
      DateTime.monday => 3,
      DateTime.tuesday => 4,
      DateTime.wednesday => 5,
      DateTime.thursday => 6,
      DateTime.friday => 7,
      _ => 1,
    };
    return (sabbathBasedDay / 7).clamp(0.08, 1.0);
  }

  void _openQuarterlyLessonList(BuildContext context, dynamic quarterly) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LessonListScreen(
          quarterlyId: quarterly.id.toString(),
          quarterlyTitle: _quarterlyTitle(quarterly, 'Lesson'),
        ),
      ),
    );
  }

  dynamic _findStandardAdultQuarterly(List<dynamic> quarterlies) {
    dynamic bestMatch;
    var bestScore = 0;

    for (final quarterly in quarterlies) {
      final title = _quarterlyTitle(quarterly, '').toLowerCase();
      final description = _quarterlyDescription(quarterly).toLowerCase();
      final id = _quarterlyId(quarterly).toLowerCase();
      final group = _quarterlyGroup(quarterly).toLowerCase();
      final haystack = '$id $title $description $group';

      final isYouthOrChild =
          haystack.contains('alive in jesus') ||
          haystack.contains('aij') ||
          haystack.contains('junior') ||
          haystack.contains('powerpoint') ||
          haystack.contains('primary') ||
          haystack.contains('kindergarten') ||
          haystack.contains('beginner') ||
          haystack.contains('baby') ||
          haystack.contains('babies') ||
          haystack.contains('cornerstone') ||
          haystack.contains('real time') ||
          haystack.contains('real-time') ||
          haystack.contains('realtime') ||
          RegExp(r'(^|[-_/])(pr|kd|bg|bb|pp|jr|cc|rtf?)($|[-_/])').hasMatch(id);
      if (isYouthOrChild) continue;

      final isNonStandardAdult =
          haystack.contains('easy reading') ||
          haystack.contains('inverse') ||
          haystack.contains('young adult') ||
          RegExp(r'(^|[-_/])(cq|inv)($|[-_/])').hasMatch(id);
      if (isNonStandardAdult) continue;

      var score = 1;
      if (title.contains('standard adult')) score += 12;
      if (title.contains('adult')) score += 8;
      if (group.contains('standard')) score += 8;
      if (group.contains('adult')) score += 6;
      if (RegExp(r'^\d{4}-\d{2}$').hasMatch(id.split('/').last)) score += 10;
      if (id.contains('ss')) score += 2;
      score += _quarterCurrencyScore(id);

      if (score > bestScore) {
        bestScore = score;
        bestMatch = quarterly;
      }
    }

    return bestScore > 0 ? bestMatch : null;
  }

  int _quarterCurrencyScore(String idRaw) {
    final candidate = _quarterIndexFromId(idRaw);
    if (candidate == null) return 0;

    final current = _currentQuarterIndex(DateTime.now());
    final delta = candidate - current;
    if (delta == 0) return 100;
    if (delta < 0) return (48 - ((-delta) * 6)).clamp(0, 48).toInt();

    // Pre-published future quarterlies should not beat the current study.
    return (16 - (delta * 6)).clamp(0, 16).toInt();
  }

  int _currentQuarterIndex(DateTime date) {
    final quarter = ((date.month - 1) ~/ 3) + 1;
    return (date.year * 4) + quarter;
  }

  int? _quarterIndexFromId(String idRaw) {
    final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(idRaw.toLowerCase());
    if (match == null) return null;

    final year = int.tryParse(match.group(1) ?? '');
    final quarter = int.tryParse(match.group(2) ?? '');
    if (year == null || quarter == null || quarter < 1 || quarter > 4) {
      return null;
    }

    return (year * 4) + quarter;
  }

  String _quarterlyTitle(dynamic quarterly, String fallback) {
    if (quarterly == null) return fallback;
    try {
      final value = quarterly.title?.toString().trim() ?? '';
      return value.isEmpty ? fallback : value;
    } catch (_) {
      return fallback;
    }
  }

  String _quarterlyDescription(dynamic quarterly) {
    if (quarterly == null) return '';
    try {
      return quarterly.description?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  String _quarterlyId(dynamic quarterly) {
    if (quarterly == null) return '';
    try {
      return quarterly.id?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  String _quarterlyGroup(dynamic quarterly) {
    if (quarterly == null) return '';
    try {
      return quarterly.group?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  String _quarterlyCover(dynamic quarterly) {
    if (quarterly == null) return '';
    try {
      return quarterly.fullCoverUrl?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  Widget _buildHeroFeatureCard(
    BuildContext context,
    _HeroStudyFeature feature,
  ) {
    return _PressableScale(
      onTap: feature.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(34),
          boxShadow: [
            BoxShadow(
              color: feature.gradient.last.withValues(alpha: 0.22),
              blurRadius: 40,
              offset: const Offset(0, 24),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (feature.imageUrl.isNotEmpty)
              Hero(
                tag: 'lesson-cover-${feature.label}',
                child: AppNetworkCoverImage(
                  imageUrl: feature.imageUrl,
                  borderRadius: BorderRadius.circular(34),
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                ),
              )
            else if (feature.imageAsset.isNotEmpty)
              Hero(
                tag: 'lesson-cover-${feature.label}',
                child: Image.asset(
                  feature.imageAsset,
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                  errorBuilder: (_, __, ___) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: feature.gradient,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                ),
              )
            else
              Hero(
                tag: 'lesson-cover-${feature.label}',
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: feature.gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withValues(alpha: 0.12),
                    Colors.black.withValues(alpha: 0.76),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              top: 22,
              child: Row(
                children: [
                  _FrostedPill(text: feature.label, icon: feature.fallbackIcon),
                  const Spacer(),
                  _ProgressRing(progress: feature.progress),
                ],
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: 24,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    feature.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 28,
                      height: 1.05,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    feature.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      color: Colors.white.withValues(alpha: 0.76),
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: feature.progress),
                            duration: const Duration(milliseconds: 900),
                            curve: Curves.easeOutCubic,
                            builder: (_, progress, __) {
                              return LinearProgressIndicator(
                                value: progress,
                                minHeight: 7,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.18,
                                ),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppTokens.accentGoldFor(
                                    Theme.of(context).brightness,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      FilledButton.icon(
                        onPressed: feature.onTap,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: Text(feature.cta),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTokens.accentGoldFor(
                            Theme.of(context).brightness,
                          ),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPremiumHeroLessonCard(BuildContext context, dynamic quarterly) {
    final appColors = Theme.of(context).extension<AppColors>();
    final title =
        quarterly?.title?.toString() ?? 'Growing in a Relationship with God';
    final subtitle =
        quarterly?.description?.toString().trim().isNotEmpty == true
        ? quarterly.description.toString()
        : 'Deepen your connection with God through daily study and reflection.';
    final imageUrl = quarterly?.fullCoverUrl?.toString() ?? '';
    final progress = _currentLessonWeekProgress();

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 22 * (1 - value)),
            child: child,
          ),
        );
      },
      child: _PressableScale(
        onTap: quarterly == null
            ? null
            : () => _handleIntelligentLessonNavigation(context, quarterly),
        child: Container(
          height: 292,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(34),
            boxShadow: [
              BoxShadow(
                color: appColors!.accent.withValues(alpha: 0.2),
                blurRadius: 40,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (imageUrl.isNotEmpty)
                AppNetworkCoverImage(
                  imageUrl: imageUrl,
                  borderRadius: BorderRadius.circular(34),
                  fit: BoxFit.cover,
                  alignment: Alignment.center,
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [appColors!.accent, appColors.accent],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.18),
                      Colors.black.withValues(alpha: 0.74),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                top: 22,
                child: Row(
                  children: [
                    _FrostedPill(
                      text: 'Lesson 6 • This Week',
                      icon: Icons.auto_stories_rounded,
                    ),
                    const Spacer(),
                    _ProgressRing(progress: progress),
                  ],
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 24,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 28,
                        height: 1.05,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.76),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: progress),
                              duration: const Duration(milliseconds: 900),
                              curve: Curves.easeOutCubic,
                              builder: (_, progress, __) {
                                return LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 7,
                                  backgroundColor: Colors.white.withValues(
                                    alpha: 0.18,
                                  ),
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    appColors!.accent,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        FilledButton(
                          onPressed: quarterly == null
                              ? null
                              : () => _handleIntelligentLessonNavigation(
                                  context,
                                  quarterly,
                                ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F2337),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 13,
                            ),
                          ),
                          child: const Text('Continue Lesson'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPremiumVerseCard(BuildContext context, DailyVerse verse) {
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final isDark = theme.brightness == Brightness.dark;
    return _PremiumSmallCard(
      minHeight: 166,
      glowColor: appColors!.accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.format_quote_rounded,
                color: theme.colorScheme.primary,
              ),
              const Spacer(),
              IconButton(
                tooltip: _dailyVerseBookmarked
                    ? 'Remove daily verse bookmark'
                    : 'Bookmark daily verse',
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggleDailyVerseBookmark(verse),
                icon: Icon(
                  _dailyVerseBookmarked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: _dailyVerseBookmarked
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            verse.text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              height: 1.45,
              color: theme.colorScheme.onSurface.withValues(
                alpha: isDark ? 0.9 : 0.82,
              ),
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            verse.reference.isEmpty ? 'Daily Verse' : verse.reference,
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumSabbathCountdown(BuildContext context) {
    final theme = Theme.of(context);
    final countdown = _timeUntilNextSabbathStart(_now);
    final days = countdown.inDays;
    final hours = countdown.inHours.remainder(24).toString().padLeft(2, '0');
    final minutes = countdown.inMinutes
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    final seconds = countdown.inSeconds
        .remainder(60)
        .toString()
        .padLeft(2, '0');
    final start = GreetingService.sabbathStart(_now);
    final end = GreetingService.sabbathEnd(_now);
    final isSabbath =
        (_now.isAtSameMomentAs(start) || _now.isAfter(start)) &&
        _now.isBefore(end);

    return _PremiumSmallCard(
      minHeight: 166,
      glowColor: const Color(0xFFFFA63D),
      child: Stack(
        children: [
          Positioned(
            right: -24,
            bottom: -28,
            child: Icon(
              Icons.wb_twilight_rounded,
              size: 92,
              color: const Color(0xFFFFA63D).withValues(alpha: 0.1),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.schedule_rounded, color: const Color(0xFFFFA63D)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sabbath Countdown',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.72,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 34),
              Text(
                isSabbath
                    ? 'Sabbath Peace'
                    : '${days}d ${hours}h ${minutes}m ${seconds}s',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isSabbath
                    ? 'Welcome the Sabbath rest'
                    : 'Starts Friday 6:30 PM',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContinueReadingCard(
    BuildContext context,
    AsyncValue<_ContinueReadingSnapshot?> continueReadingAsync,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final snapshot = continueReadingAsync.valueOrNull;
    final book = snapshot?.book;
    final title = book?.title ?? 'Open EGW Library';
    final author = book?.author ?? 'Spirit of Prophecy writings';
    final progress = snapshot?.progress ?? 0.0;
    final progressLabel = snapshot == null
        ? 'Start'
        : '${(progress * 100).round().clamp(1, 99)}%';

    return _GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 64,
              height: 84,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF6B4F3E), Color(0xFFC98D57)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: book == null
                  ? const Icon(Icons.auto_stories_rounded, color: Colors.white)
                  : Image.asset(
                      book.coverImage,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.auto_stories_rounded,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  author,
                  style: GoogleFonts.poppins(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress > 0 ? progress : null,
                          minHeight: 6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      progressLabel,
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _RoundActionButton(
            icon: book == null
                ? Icons.arrow_forward_rounded
                : Icons.play_arrow_rounded,
            onTap: () {
              final currentSnapshot = snapshot;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => book == null || currentSnapshot == null
                      ? const EGWLibraryScreen()
                      : EGWBookDetailScreen(
                          bookMeta: book,
                          initialChapterIndex: currentSnapshot.chapterIndex,
                          initialIndex: currentSnapshot.scrollIndex,
                        ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBibleContinueReadingCard(
    BuildContext context,
    _BibleContinueReadingSnapshot snapshot,
  ) {
    final theme = Theme.of(context);
    return _GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: 64,
              height: 84,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2C3E50), Color(0xFF5C6BC0)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.18),
                    blurRadius: 18,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: const Icon(Icons.menu_book_rounded, color: Colors.white),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bible',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  snapshot.reference,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatTimeAgo(snapshot.lastReadAt),
                  style: GoogleFonts.poppins(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.48),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _RoundActionButton(
            icon: Icons.play_arrow_rounded,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => BibleReaderScreen(
                    chapterId: snapshot.chapterId,
                    reference: snapshot.reference,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String _formatTimeAgo(int timestampMillis) {
    final now = DateTime.now();
    final date = DateTime.fromMillisecondsSinceEpoch(timestampMillis);
    final diff = now.difference(date);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${date.month}/${date.day}/${date.year}';
  }

  Widget _buildTodayStudyCard(BuildContext context, dynamic quarterly) {
    final theme = Theme.of(context);
    final title = quarterly?.title?.toString() ?? 'Sabbath School Lesson';
    final imageUrl = _quarterlyCover(quarterly);
    return _PressableScale(
      onTap: quarterly == null
          ? () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const HomeScreen()),
              );
            }
          : () => _handleIntelligentLessonNavigation(context, quarterly),
      child: _GlassPanel(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 58,
                height: 58,
                child: imageUrl.isEmpty
                    ? const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF153A5B), Color(0xFF47B4C5)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Icon(
                          Icons.menu_book_rounded,
                          color: Colors.white,
                        ),
                      )
                    : AppNetworkCoverImage(
                        imageUrl: imageUrl,
                        borderRadius: BorderRadius.circular(20),
                        fit: BoxFit.cover,
                      ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sabbath School Lesson',
                    style: GoogleFonts.poppins(
                      color: AppTokens.accentGoldFor(
                        Theme.of(context).brightness,
                      ),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Read • Study • Reflect • Pray',
                    style: GoogleFonts.poppins(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.58,
                      ),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_rounded,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExploreCategories(BuildContext context) {
    final items = [
      _ExploreData(
        'EGW Library',
        Icons.library_books_rounded,
        'assets/Images/egw.png',
        const [Color(0xFF3B2C24), Color(0xFF9D7049)],
        const EGWLibraryScreen(),
      ),
      _ExploreData(
        'Hymns',
        Icons.music_note_rounded,
        'assets/Images/hymns.png',
        const [Color(0xFF76313A), Color(0xFFD99045)],
        const HymnalScreen(),
      ),
      _ExploreData(
        'Bible',
        Icons.auto_stories_rounded,
        'assets/Images/bible.png',
        const [Color(0xFF102A52), Color(0xFF2F80ED)],
        const BibleScreen(),
      ),
      _ExploreData(
        'Mission Stories',
        Icons.public_rounded,
        'assets/Images/mission-stories.png',
        const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        const MissionQuarterlyLibraryScreen(),
      ),
      _ExploreData(
        'Kids & Youth',
        Icons.child_care_rounded,
        'assets/Images/kids-&-youth.png',
        const [Color(0xFF274060), Color(0xFF78C6A3)],
        const AliveInJesusScreen(),
      ),
      _ExploreData(
        'Devotionals',
        Icons.local_florist_rounded,
        'assets/Images/devotionals/ag_cover.png',
        const [Color(0xFF5C2E46), Color(0xFFCE7F5C)],
        const DevotionalsLibraryScreen(),
      ),
    ];

    return SizedBox(
      height: 128,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) =>
            _ExploreCategoryCard(data: items[index]),
      ),
    );
  }

  Widget _buildDownloadsSummaryCard(
    BuildContext context,
    AsyncValue<DownloadSummary> summaryAsync,
  ) {
    final theme = Theme.of(context);
    final summary = summaryAsync.valueOrNull;
    final subtitle = summary == null
        ? 'Checking offline library...'
        : summary.compactLabel;
    return _PressableScale(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const DownloadsScreen()),
        );
      },
      child: _GlassPanel(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.download_for_offline_rounded,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Available Offline',
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.62,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 50,
              height: 50,
              child: CircularProgressIndicator(
                value: summary?.progress ?? 0.18,
                strokeWidth: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniAudioPlayer(
    BuildContext context,
    AsyncValue<Hymn?> dailyHymnAsync,
    AudioState audioState,
  ) {
    final theme = Theme.of(context);
    final appColors = theme.extension<AppColors>();
    final isDark = theme.brightness == Brightness.dark;
    final fallbackHymn = dailyHymnAsync.valueOrNull;
    final hymn = audioState.currentHymn ?? fallbackHymn;
    final title = hymn?.title ?? 'Daily Hymn';
    final subtitle = hymn == null
        ? 'Preparing today\'s hymn'
        : 'Hymns • #${hymn.id}';
    final hasDuration = audioState.duration.inMilliseconds > 0;
    final progress = hasDuration
        ? (audioState.position.inMilliseconds /
                  audioState.duration.inMilliseconds)
              .clamp(0.0, 1.0)
              .toDouble()
        : 0.0;

    Future<void> playTarget() async {
      final target = hymn ?? fallbackHymn;
      if (target == null) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const HymnalScreen()),
        );
        return;
      }

      final success = await ref.read(audioProvider.notifier).playHymn(target);
      if (!success && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No MIDI tune is available for hymn #${target.id}.'),
          ),
        );
      }
    }

    Future<void> playAdjacent(int direction) async {
      final hymns = ref
          .read(allHymnsProvider)
          .maybeWhen(data: (items) => items, orElse: () => const <Hymn>[]);
      if (hymns.isEmpty) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const HymnalScreen()),
        );
        return;
      }

      final current = audioState.currentHymn ?? hymn ?? fallbackHymn;
      final currentIndex = current == null
          ? 0
          : hymns.indexWhere((item) => item.id == current.id);
      final safeIndex = currentIndex < 0 ? 0 : currentIndex;
      final nextIndex = (safeIndex + direction) % hymns.length;
      final target =
          hymns[nextIndex < 0 ? nextIndex + hymns.length : nextIndex];

      final success = await ref.read(audioProvider.notifier).playHymn(target);
      if (!success && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No MIDI tune is available for hymn #${target.id}.'),
          ),
        );
      }
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isDark
                ? appColors!.surface.withValues(alpha: 0.92)
                : Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.6),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.12),
                blurRadius: 26,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const HymnalScreen()),
                ),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      colors: [appColors!.accent, appColors.accent],
                    ),
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.58,
                        ),
                      ),
                    ),
                    if (audioState.currentHymn != null) ...[
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: hymn == null ? null : () => playAdjacent(-1),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              _RoundActionButton(
                icon: audioState.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                onTap: playTarget,
                compact: true,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: hymn == null ? null : () => playAdjacent(1),
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroSkeleton(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 292,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(34),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.auto_stories_rounded,
        color: theme.colorScheme.onSurfaceVariant,
        size: 34,
      ),
    );
  }

  Widget _buildHeroError(BuildContext context) {
    return _GlassPanel(
      padding: const EdgeInsets.all(24),
      child: SimpleErrorView(
        onRetry: () {
          ref.invalidate(quarterlyListProvider);
          ref.invalidate(aliveInJesusResourcesProvider);
        },
      ),
    );
  }

  String _timeGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  String _firstName(User? user) {
    final name = (user?.displayName ?? '').trim();
    if (name.isNotEmpty) return name.split(RegExp(r'\s+')).first;
    final email = user?.email ?? '';
    if (email.contains('@')) return email.split('@').first;
    return 'Friend';
  }

  String _dailyVerseBookmarkKey(DailyVerse verse) {
    final reference = verse.reference.trim().toLowerCase();
    final textHash = verse.text.trim().hashCode;
    return 'dashboard_daily_verse_bookmark_${reference}_$textHash';
  }

  Future<void> _toggleDailyVerseBookmark(DailyVerse verse) async {
    final prefs = await SharedPreferences.getInstance();
    final next = !_dailyVerseBookmarked;
    await prefs.setBool(_dailyVerseBookmarkKey(verse), next);
    if (!mounted) return;
    setState(() => _dailyVerseBookmarked = next);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          next ? 'Daily verse bookmarked.' : 'Daily verse bookmark removed.',
        ),
      ),
    );
  }

  // --- WIDGET HELPERS ---

  Widget _buildDailyVerseCard(DailyVerse verse) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF2C3E50), Color(0xFF4CA1AF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2C3E50).withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Icon(Icons.format_quote, color: Colors.white54, size: 32),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _handleVerseNavigation(verse.reference),
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 4,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Row(
                      children: [
                        Text(
                          "Read Now",
                          style: TextStyle(
                            color: Color(0xFF2C3E50),
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: Color(0xFF2C3E50),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            verse.text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              height: 1.4,
              fontWeight: FontWeight.w500,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            "- ${verse.reference}",
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDonateCard(BuildContext context, bool isDark) {
    const textColor = Colors.white;
    const subTextColor = Colors.white70;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color.fromRGBO(255, 125, 45, 59),
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [
            Color(0xFF7D2D3B),
            Color.fromARGB(255, 55, 31, 162),
          ], // Purple Gradient
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7D2D3B).withValues(alpha: 0.4),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.volunteer_activism,
                  color: Color.fromARGB(255, 255, 255, 255),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                "SUPPORT THE MINISTRY",
                style: TextStyle(
                  color: Color.fromARGB(255, 255, 255, 255),
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            "Your giving changes lives.",
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 20,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            "Help us develop more resources and reach more souls by supporting this ministry today.",
            style: TextStyle(color: subTextColor, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (c) => const DonateScreen()),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color.fromARGB(255, 255, 255, 255),
                foregroundColor: const Color(0xFF7D2D3B),
                elevation: 4,
                shadowColor: Colors.black26,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
              ),
              child: const Text(
                "GIVE NOW",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ✅ 4. SINGLE DEFINITION OF THIS CARD
  Widget _buildSabbathSchoolCard(
    BuildContext context,
    dynamic quarterly,
    bool isDark,
  ) {
    final cardColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subTextColor = isDark ? Colors.grey[400] : Colors.grey[600];

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 12,
        ),
        leading: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: const Color(0xFF7D2D3B).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            image: DecorationImage(
              image: NetworkImage(quarterly.fullCoverUrl),
              fit: BoxFit.cover,
            ),
          ),
        ),
        title: Text(
          quarterly.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: textColor,
          ),
        ),
        subtitle: Text(
          quarterly.humanDate,
          style: TextStyle(color: subTextColor),
        ),

        // SWITCH ICON WITH SPINNER IF LOADING
        trailing: _isLessonLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),

        onTap: _isLessonLoading
            ? null // Disable click while loading
            : () => _handleIntelligentLessonNavigation(context, quarterly),
      ),
    );
  }

  Widget _buildQuickStudyGrid(BuildContext context) {
    final List<Map<String, dynamic>> items = [
      {
        'title': 'Lesson',
        'img': 'assets/Images/lesson.png',
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (c) => const HomeScreen()),
        ),
      },
      {
        'title': 'Bible',
        'img': 'assets/Images/bible.png',
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (c) => const BibleScreen()),
        ),
      },
      {
        'title': 'EGW',
        'img': 'assets/Images/egw.png',
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (c) => const EGWLibraryScreen()),
        ),
      },
      {
        'title': 'Devotionals',
        'img': 'assets/Images/sermons.png',
        'onTap': () => Navigator.push(
          context,
          MaterialPageRoute(builder: (c) => const DevotionalsLibraryScreen()),
        ),
      },
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 1.2,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        return _buildImageTile(
          context,
          items[index]['title'],
          items[index]['img'],
          items[index]['onTap'],
        );
      },
    );
  }

  Widget _buildImageTile(
    BuildContext context,
    String title,
    String imagePath,
    VoidCallback? onTap,
  ) {
    final appColors = Theme.of(context).extension<AppColors>();
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                imagePath,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    color: appColors!.textSecondary,
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.broken_image_outlined,
                      color: Colors.white70,
                      size: 34,
                    ),
                  );
                },
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.7),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMissionQuarterlyTile(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (c) => const MissionQuarterlyLibraryScreen(),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF7D2D3B),
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          children: [
            Icon(Icons.public, color: Colors.white),
            SizedBox(width: 16),
            Text(
              "Mission Quarterly",
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            Spacer(),
            Icon(Icons.arrow_forward_ios, color: Colors.white70, size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildAliveInJesusTile(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (c) => const AliveInJesusScreen()),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          // Matches your Royal Navy branding (0xFF142042)
          // or keep your specific deep blue: Color.fromARGB(255, 1, 14, 76)
          color: const Color(0xFF142042),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2), // Softer shadow
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: const Row(
          children: [
            // Updated Icon: Represents the younger demographic better than a book
            Icon(Icons.child_care_rounded, color: Colors.white, size: 32),
            SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Children & Youth", // UPDATED: Reflects the wider scope
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 17, // Slightly larger for emphasis
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    "Alive in Jesus, Cornerstone, PowerPoints...", // UPDATED: Shows variety
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, color: Colors.white70, size: 16),
          ],
        ),
      ),
    );
  }

  // ✅ FIX: Robust Navigation Logic
  void _handleVerseNavigation(String reference) {
    debugPrint("Attempting to navigate to reference: $reference");

    // 1. Try to parse the reference
    final parsed = parseBibleReference(reference);

    if (parsed != null) {
      final String bookName = parsed['book'];
      final int chapter = parsed['chapter'];
      final int verse = parsed['verse'];

      // 2. Get the ID required by your database (e.g., '1 John' -> '1JN')
      final String bookId = _getBookId(bookName);

      // 3. Construct the ID.
      // NOTE: Ensure your BibleReaderScreen expects "1JN.3" format.
      final String chapterId = "$bookId.$chapter";

      debugPrint("Parsed successfully. Opening: $chapterId");

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => BibleReaderScreen(
            chapterId: chapterId,
            reference: "$bookName $chapter", // Clean title for the app bar
            targetVerse: verse, // Scroll to this verse
          ),
        ),
      );
    } else {
      debugPrint("Parsing failed for '$reference'. Opening generic Bible.");
      // Fallback: Open Bible main screen if parsing fails
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const BibleScreen()),
      );
    }
  }

  // ✅ FIX: Robust String Parsing using Regex
  Map<String, dynamic>? parseBibleReference(String reference) {
    try {
      final cleanRef = reference.trim();

      // Regex to separate:
      // Group 1: Book Name (Letters, spaces, optional starting numbers)
      // Group 2: Chapter (Digits)
      // Group 3: Verse (Digits, ignores ranges like -10)
      // Example matches: "John 3:16", "1 John 1:9", "Song of Solomon 2:4"
      final RegExp regex = RegExp(r'^([\d\w\s]+?)\s+(\d+):(\d+)');
      final match = regex.firstMatch(cleanRef);

      if (match != null) {
        String book = match.group(1)!.trim();
        int chapter = int.parse(match.group(2)!);
        int verse = int.parse(match.group(3)!);

        // Normalize special case names if necessary
        if (book == "Psalm") book = "Psalms";
        if (book == "Songs" || book == "Song") book = "Song of Solomon";

        return {'book': book, 'chapter': chapter, 'verse': verse};
      }
      return null;
    } catch (e) {
      debugPrint("Regex Parse Error: $e");
      return null;
    }
  }

  // ✅ FIX: Mapped to match BibleApiService keys exactly
  String _getBookId(String bookName) {
    final name = bookName.trim();

    // Map Full English Names -> Database IDs (e.g. "Philippians" -> "Phil")
    final map = {
      'Genesis': 'Gen',
      'Exodus': 'Exod',
      'Leviticus': 'Lev',
      'Numbers': 'Num',
      'Deuteronomy': 'Deut',
      'Joshua': 'Josh',
      'Judges': 'Judg',
      'Ruth': 'Ruth',
      '1 Samuel': '1Sam',
      '2 Samuel': '2Sam',
      '1 Kings': '1Kgs',
      '2 Kings': '2Kgs',
      '1 Chronicles': '1Chr',
      '2 Chronicles': '2Chr',
      'Ezra': 'Ezra',
      'Nehemiah': 'Neh',
      'Esther': 'Esth',
      'Job': 'Job',
      'Psalms': 'Ps',
      'Psalm': 'Ps',
      'Proverbs': 'Prov',
      'Ecclesiastes': 'Eccl',
      'Song of Solomon': 'Song',
      'Isaiah': 'Isa',
      'Jeremiah': 'Jer',
      'Lamentations': 'Lam',
      'Ezekiel': 'Ezek',
      'Daniel': 'Dan',
      'Hosea': 'Hos',
      'Joel': 'Joel',
      'Amos': 'Amos',
      'Obadiah': 'Obad',
      'Jonah': 'Jonah',
      'Micah': 'Mic',
      'Nahum': 'Nah',
      'Habakkuk': 'Hab',
      'Zephaniah': 'Zeph',
      'Haggai': 'Hag',
      'Zechariah': 'Zech',
      'Malachi': 'Mal',
      'Matthew': 'Matt',
      'Mark': 'Mark',
      'Luke': 'Luke',
      'John': 'John',
      'Acts': 'Acts',
      'Romans': 'Rom',
      '1 Corinthians': '1Cor',
      '2 Corinthians': '2Cor',
      'Galatians': 'Gal',
      'Ephesians': 'Eph',
      'Philippians': 'Phil',
      'Colossians': 'Col',
      '1 Thessalonians': '1Thess',
      '2 Thessalonians': '2Thess',
      '1 Timothy': '1Tim',
      '2 Timothy': '2Tim',
      'Titus': 'Titus',
      'Philemon': 'Phlm',
      'Hebrews': 'Heb',
      'James': 'Jas',
      '1 Peter': '1Pet',
      '2 Peter': '2Pet',
      '1 John': '1John',
      '2 John': '2John',
      '3 John': '3John',
      'Jude': 'Jude',
      'Revelation': 'Rev',
    };

    // Return the mapped ID, or title-case the input if not found (fallback)
    return map[name] ??
        (name.length > 1 ? name[0].toUpperCase() + name.substring(1) : name);
  }
}

class _PremiumSectionTitle extends StatelessWidget {
  final String title;
  final Color? color;

  const _PremiumSectionTitle({required this.title, this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: GoogleFonts.poppins(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: color ?? Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

class _PremiumSmallCard extends StatelessWidget {
  final Widget child;
  final double minHeight;
  final Color glowColor;

  const _PremiumSmallCard({
    required this.child,
    required this.minHeight,
    required this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    return _GlassPanel(
      minHeight: minHeight,
      glowColor: glowColor,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}

class _GlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? minHeight;
  final Color? glowColor;

  const _GlassPanel({
    required this.child,
    required this.padding,
    this.minHeight,
    this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: BoxConstraints(minHeight: minHeight ?? 0),
      padding: padding,
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.075)
            : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.56),
        ),
        boxShadow: [
          BoxShadow(
            color: (glowColor ?? Colors.black).withValues(
              alpha: glowColor == null ? (isDark ? 0.2 : 0.08) : 0.16,
            ),
            blurRadius: glowColor == null ? 22 : 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _ReminderLessonMatch {
  final Quarterly quarterly;
  final Lesson lesson;

  const _ReminderLessonMatch({required this.quarterly, required this.lesson});
}

class _NotificationBellButton extends ConsumerStatefulWidget {
  @override
  ConsumerState<_NotificationBellButton> createState() =>
      _NotificationBellButtonState();
}

class _NotificationBellButtonState
    extends ConsumerState<_NotificationBellButton> {
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _loadUnreadCount();
  }

  Future<void> _loadUnreadCount() async {
    final count = await NotificationHistoryService.unreadCount();
    if (mounted) setState(() => _unreadCount = count);
  }

  Future<void> _markNotificationAsRead(String id) async {
    if (_unreadCount > 0 && mounted) {
      setState(() => _unreadCount = _unreadCount - 1);
    }
    await NotificationHistoryService.markAsRead(id);
    await _loadUnreadCount();
  }

  Future<void> _markAllNotificationsAsRead() async {
    if (mounted) setState(() => _unreadCount = 0);
    await NotificationHistoryService.markAllAsRead();
    await _loadUnreadCount();
  }

  Future<void> _showNotificationSheet() async {
    final notifications = await NotificationHistoryService.load();
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _NotificationSheet(
        notifications: notifications,
        onMarkAllRead: () async {
          await _markAllNotificationsAsRead();
        },
        onMarkRead: (String id) async {
          await _markNotificationAsRead(id);
        },
        onTapNotification: (AppNotification notification) async {
          await _handleNotificationTap(ctx, notification);
        },
        onDismissed: _loadUnreadCount,
      ),
    );
  }

  Future<void> _handleNotificationTap(
    BuildContext context,
    AppNotification notification,
  ) async {
    final payload = notification.payload;
    final lessonPayload = NotificationService.parseLessonPayload(payload);
    if (lessonPayload != null) {
      _openLessonInReader(
        context,
        lessonPayload.lessonIndex,
        lessonPayload.lessonTitle,
      );
      return;
    }

    final bibleReference = NotificationService.parseBiblePayload(payload);
    if (bibleReference != null) {
      _openBibleInReader(context, bibleReference);
      return;
    }

    if (payload == null || payload.isEmpty || payload == 'open_today_lesson') {
      await _openLessonForDate(context, notification.timestamp);
    }
  }

  void _openLessonInReader(
    BuildContext context,
    String lessonIndex,
    String title,
  ) {
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => MainNavigation(
          initialIndex: 1,
          initialLessonIndex: lessonIndex,
          initialLessonTitle: title,
        ),
      ),
      (route) => false,
    );
  }

  void _openBibleInReader(BuildContext context, String reference) {
    final parsed = BibleReferenceParser.parse(
      reference,
      BibleReferenceParser.resolveBookId,
    );
    if (parsed.isEmpty) {
      _openAppHome(context);
      return;
    }

    final String bookId = (parsed['bookId'] ?? '').toString();
    final int chapter = parsed['chapter'] is int
        ? parsed['chapter'] as int
        : int.tryParse('${parsed['chapter']}') ?? 1;
    final String fullName = (parsed['fullName'] ?? bookId).toString();
    final String verseString = (parsed['verseString'] ?? '').toString();

    if (bookId.isEmpty || chapter <= 0) {
      _openAppHome(context);
      return;
    }

    final int? targetVerse = _extractFirstVerse(verseString);

    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => MainNavigation(
          initialIndex: 1,
          initialBibleChapterId: '$bookId.$chapter',
          initialBibleReference: '$fullName $chapter',
          initialBibleTargetVerse: targetVerse,
        ),
      ),
      (route) => false,
    );
  }

  Future<void> _openLessonForDate(
    BuildContext context,
    DateTime notificationDate,
  ) async {
    try {
      final quarterlies = await ref.read(quarterlyListProvider.future);
      if (quarterlies.isEmpty) {
        _openAppHome(context);
        return;
      }

      final localDate = notificationDate.toLocal();
      final targetDate = DateTime(
        localDate.year,
        localDate.month,
        localDate.day,
      );
      final dateFormat = DateFormat('dd/MM/yyyy');
      final match = await _findLessonForDateAcrossQuarterlies(
        quarterlies,
        targetDate,
        dateFormat,
      );

      if (match == null) {
        _openAppHome(context);
        return;
      }

      final currentQuarterly = match.quarterly;
      final matchedLesson = match.lesson;
      final lessonStart = dateFormat.parse(matchedLesson.startDate);
      var dayIndex = targetDate.difference(lessonStart).inDays + 1;
      if (dayIndex < 1) dayIndex = 1;
      if (dayIndex > 7) dayIndex = 7;
      final dayString = dayIndex.toString().padLeft(2, '0');

      var cleanQId = currentQuarterly.id.replaceAll('quarterlies/', '');
      if (!cleanQId.startsWith('en/') && !cleanQId.startsWith('sw/')) {
        final lang = ref.read(languageProvider);
        cleanQId = '$lang/$cleanQId';
      }

      var lessonIndex = matchedLesson.id;
      if (lessonIndex.contains('/')) {
        lessonIndex = lessonIndex.split('/').last;
      }

      final targetReadId = '$cleanQId/$lessonIndex/$dayString';

      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => MainNavigation(
            initialIndex: 1,
            initialLessonIndex: targetReadId,
            initialLessonTitle: matchedLesson.title,
          ),
        ),
        (route) => false,
      );
    } catch (e) {
      debugPrint('Notification tap navigation error: $e');
      _openAppHome(context);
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
          debugPrint('Notification tap skipped quarterly ${quarterly.id}: $e');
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
        final start = dateFormat.parse(lesson.startDate);
        final end = dateFormat.parse(lesson.endDate);
        if ((targetDate.isAtSameMomentAs(start) || targetDate.isAfter(start)) &&
            (targetDate.isAtSameMomentAs(end) || targetDate.isBefore(end))) {
          return lesson;
        }
      } catch (e) {
        debugPrint(
          "Notification lesson date parse failed for '${lesson.startDate}'/'${lesson.endDate}': $e",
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

  int? _extractFirstVerse(String verseString) {
    final trimmed = verseString.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(r'\d+').firstMatch(trimmed);
    if (match == null) return null;
    return int.tryParse(match.group(0)!);
  }

  void _openAppHome(BuildContext context) {
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const MainNavigation(initialIndex: 0)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Tooltip(
      message: 'Notifications',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _showNotificationSheet,
          child: Ink(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.white.withValues(alpha: 0.88),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.55),
              ),
            ),
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    _unreadCount > 0
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_outlined,
                    color: theme.colorScheme.onSurface,
                  ),
                  if (_unreadCount > 0)
                    Positioned(
                      right: -6,
                      top: -6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          _unreadCount > 9 ? '9+' : '$_unreadCount',
                          style: TextStyle(
                            color: theme.colorScheme.onError,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationSheet extends StatelessWidget {
  final List<AppNotification> notifications;
  final VoidCallback onMarkAllRead;
  final void Function(String id) onMarkRead;
  final Future<void> Function(AppNotification notification) onTapNotification;
  final VoidCallback onDismissed;

  const _NotificationSheet({
    required this.notifications,
    required this.onMarkAllRead,
    required this.onMarkRead,
    required this.onTapNotification,
    required this.onDismissed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = notifications.where((n) => !n.isRead).length;

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.85,
      expand: false,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Notifications',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  Row(
                    children: [
                      if (unread > 0)
                        TextButton(
                          onPressed: () {
                            onMarkAllRead();
                            Navigator.pop(context);
                          },
                          child: const Text('Mark all read'),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ],
              ),
              const Divider(),
              if (notifications.isEmpty)
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 48,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.3,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No past reminders yet',
                          style: TextStyle(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemCount: notifications.length,
                    itemBuilder: (context, index) {
                      final notification = notifications[index];
                      return Dismissible(
                        key: ValueKey(notification.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          color: theme.colorScheme.error,
                          child: Icon(
                            Icons.delete_outline,
                            color: theme.colorScheme.onError,
                          ),
                        ),
                        onDismissed: (_) {
                          onDismissed();
                        },
                        child: InkWell(
                          onTap: () async {
                            if (!notification.isRead) {
                              onMarkRead(notification.id);
                            }
                            await onTapNotification(notification);
                            onDismissed();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                            decoration: BoxDecoration(
                              color: notification.isRead
                                  ? Colors.transparent
                                  : theme.colorScheme.primary.withValues(
                                      alpha: 0.05,
                                    ),
                              border: Border(
                                bottom: BorderSide(
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!notification.isRead)
                                  Container(
                                    width: 8,
                                    height: 8,
                                    margin: const EdgeInsets.only(
                                      top: 6,
                                      right: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                else
                                  const SizedBox(width: 18),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        notification.title,
                                        style: TextStyle(
                                          fontWeight: notification.isRead
                                              ? FontWeight.normal
                                              : FontWeight.bold,
                                          color: theme.colorScheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        notification.body,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: theme.colorScheme.onSurface
                                              .withValues(alpha: 0.6),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _formatTimestamp(
                                          notification.timestamp,
                                        ),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.colorScheme.onSurface
                                              .withValues(alpha: 0.4),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  String _formatTimestamp(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.month}/${dt.day}/${dt.year}';
  }
}

class _GlassIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Ink(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.white.withValues(alpha: 0.88),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.55),
              ),
            ),
            child: Icon(icon, color: theme.colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}

class _PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _PressableScale({required this.child, this.onTap});

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOut,
      child: GestureDetector(
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => _pressed = false),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: widget.child,
      ),
    );
  }
}

class _FrostedPill extends StatelessWidget {
  final String text;
  final IconData icon;

  const _FrostedPill({required this.text, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 7),
          Text(
            text,
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  final double progress;

  const _ProgressRing({required this.progress});

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return SizedBox(
      width: 52,
      height: 52,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, value, __) => CircularProgressIndicator(
              value: value,
              strokeWidth: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              valueColor: AlwaysStoppedAnimation<Color>(appColors!.accent),
            ),
          ),
          Text(
            '${(progress * 100).round()}%',
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool compact;

  const _RoundActionButton({
    required this.icon,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final size = compact ? 38.0 : 46.0;
    return Material(
      color: Theme.of(context).colorScheme.primary,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

class _HeroStudyFeature {
  final String label;
  final String title;
  final String subtitle;
  final String cta;
  final String imageUrl;
  final String imageAsset;
  final IconData fallbackIcon;
  final List<Color> gradient;
  final double progress;
  final VoidCallback onTap;

  const _HeroStudyFeature({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.cta,
    required this.imageUrl,
    this.imageAsset = '',
    required this.fallbackIcon,
    required this.gradient,
    required this.progress,
    required this.onTap,
  });
}

class _ExploreData {
  final String title;
  final IconData icon;
  final String imageAsset;
  final List<Color> gradient;
  final Widget destination;

  const _ExploreData(
    this.title,
    this.icon,
    this.imageAsset,
    this.gradient,
    this.destination,
  );
}

class _ExploreCategoryCard extends StatelessWidget {
  final _ExploreData data;

  const _ExploreCategoryCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return SizedBox(
      width: 142,
      child: _PressableScale(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => data.destination),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.58),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                data.imageAsset,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: data.gradient,
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      data.gradient.first.withValues(alpha: 0.15),
                      data.gradient.last.withValues(alpha: 0.76),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(data.icon, color: Colors.white),
                    ),
                    const Spacer(),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
