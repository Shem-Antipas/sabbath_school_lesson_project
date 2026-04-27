import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart'; // ✅ Added for Date Logic
import 'dart:async';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

// --- SERVICES & PROVIDERS ---
import '../services/daily_verse_service.dart';
import '../services/greeting_service.dart';
import '../services/notification_service.dart';
import '../providers/data_providers.dart';

// --- SCREENS ---
import 'settings_screen.dart';
import 'bible_screen.dart';
import 'bible_reader_screen.dart';
import 'egw_library_screen.dart';
import 'home_screen.dart';
import 'lesson_list_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import 'devotionals_library_screen.dart';
import 'donate_screen.dart'; // ✅ NEW: Import Donate Screen
import 'reader_screen.dart'; // ✅ NEW: Import Reader Screen (Ensure filename matches)
import 'alive_in_jesus_screen.dart'; // ✅ Add this import
import 'mission_quarterly_library_screen.dart';
import '../providers/theme_provider.dart';
import '../widgets/app_ui.dart';

// --- WIDGETS ---
import 'package:sda_lesson_app/widgets/simple_error_view.dart';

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

  bool _isLessonLoading = false;
  DateTime _now = DateTime.now();
  Timer? _clockTicker;

  @override
  void initState() {
    super.initState();
    _clockTicker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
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
        setState(() {
          _todayVerse = verse;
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
    super.dispose();
  }

  // ✅ 2. NAVIGATION LOGIC (Uses _isLessonLoading)
  Future<void> _handleIntelligentLessonNavigation(
    BuildContext context,
    dynamic quarterly,
  ) async {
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
        if (!cleanQId.startsWith('en/')) cleanQId = "en/$cleanQId";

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
            MaterialPageRoute(
              builder: (context) => ReaderScreen(
                lessonIndex: targetReadId!,
                lessonTitle: targetTitle!,
              ),
            ),
          );
        } else {
          // Fallback to list
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => LessonListScreen(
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
          MaterialPageRoute(
            builder: (context) => LessonListScreen(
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

  Widget _buildSabbathCountdownCard(bool isDark) {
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

    final surfaceColor = isDark
        ? const Color(0xFF17181D)
        : const Color(0xFFF4F7FC);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.07)
        : const Color(0xFFE1E7F3);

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
              color: isDark ? Colors.lightBlueAccent : const Color(0xFF3453B8),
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
                              ? Colors.lightBlueAccent.withValues(alpha: 0.14)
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
                                ? Colors.lightBlueAccent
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
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.wb_twilight, color: Color(0xFFDAA520), size: 50),
                  SizedBox(height: 15),
                  Text(
                    "Happy Sabbath!",
                    style: TextStyle(
                      color: Color(0xFF06275C),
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

  Future<void> _launchHelpFeedbackEmail(BuildContext context) async {
    final uri = Uri(
      scheme: 'mailto',
      path: 'antipasshem@gmail.com',
      queryParameters: {'subject': 'Advent Study Hub Feedback'},
    );

    final ok = await launchUrl(uri);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not open email app.")),
      );
    }
  }

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final uri = Uri.parse(
      'https://sites.google.com/view/ash-privacy-policy/home',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not open Privacy Policy.")),
      );
    }
  }

  Future<void> _shareAppFromDashboard(BuildContext context) async {
    await Share.share(
      'Check out Advent Study Hub! Download here: https://play.google.com/store/apps/details?id=adventist.study.hub',
    );
  }

  Future<void> _rateAndReview(BuildContext context) async {
    const packageId = 'adventist.study.hub';
    final marketUri = Uri.parse('market://details?id=$packageId');
    final webUri = Uri.parse(
      'https://play.google.com/store/apps/details?id=$packageId',
    );

    final openedMarket = await launchUrl(
      marketUri,
      mode: LaunchMode.externalApplication,
    );
    if (!openedMarket) {
      final openedWeb = await launchUrl(
        webUri,
        mode: LaunchMode.externalApplication,
      );
      if (!openedWeb && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Could not open Play Store link.")),
        );
      }
    }
  }

  void _showDashboardSettingsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final themeMode = ref.watch(themeProvider);
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final bgColor = isDark ? const Color(0xFF1E1E1E) : Colors.white;
            final titleColor = isDark ? Colors.white : Colors.black87;
            final subtitleColor = isDark ? Colors.grey[400] : Colors.grey[600];

            Widget modeChip({
              required ThemeMode mode,
              required String label,
              required IconData icon,
            }) {
              final selected = themeMode == mode;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => ref.read(themeProvider.notifier).setTheme(mode),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: selected
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: 0.16)
                          : (isDark ? Colors.grey[900] : Colors.grey[100]),
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icon,
                          size: 20,
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : (isDark ? Colors.grey[400] : Colors.grey[700]),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected
                                ? Theme.of(context).colorScheme.primary
                                : titleColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return SafeArea(
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey[700] : Colors.grey[300],
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      "Dashboard Settings",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Theme Switcher",
                      style: TextStyle(fontSize: 13, color: subtitleColor),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        modeChip(
                          mode: ThemeMode.system,
                          label: "System",
                          icon: Icons.brightness_auto,
                        ),
                        const SizedBox(width: 10),
                        modeChip(
                          mode: ThemeMode.light,
                          label: "Light",
                          icon: Icons.light_mode,
                        ),
                        const SizedBox(width: 10),
                        modeChip(
                          mode: ThemeMode.dark,
                          label: "Dark",
                          icon: Icons.dark_mode,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      "Support",
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: titleColor,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.help_outline),
                      title: const Text("Help & Feedback"),
                      subtitle: const Text("Email: antipasshem@gmail.com"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                      onTap: () => _launchHelpFeedbackEmail(context),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: const Text("Privacy Policy"),
                      trailing: const Icon(Icons.open_in_new, size: 16),
                      onTap: () => _openPrivacyPolicy(context),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Community",
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: titleColor,
                      ),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.share_outlined),
                      title: const Text("Share App"),
                      onTap: () => _shareAppFromDashboard(context),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.star_rate_rounded),
                      title: const Text("Rate & Review"),
                      onTap: () => _rateAndReview(context),
                    ),
                    const SizedBox(height: 4),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.tune),
                      title: const Text("Open Full Settings"),
                      trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SettingsScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayVerse = _todayVerse;
    final asyncQuarterlies = ref.watch(quarterlyListProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final backgroundColor = isDark
        ? const Color(0xFF121212)
        : const Color(0xFFFBFBFD);
    final textColor = isDark ? Colors.white : Colors.black87;
    final iconColor = isDark ? Colors.white : Colors.black87;
    final avatarBg = isDark ? Colors.grey[800] : Colors.grey[200];

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 92.0,
            floating: true,
            pinned: true,
            elevation: 0,
            backgroundColor: backgroundColor,
            centerTitle: false,
            title: StreamBuilder<User?>(
              stream: FirebaseAuth.instance.userChanges(),
              builder: (context, snapshot) {
                final user = snapshot.data;
                return Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    _getGreeting(user),
                    style: TextStyle(
                      color: textColor,
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                );
              },
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: IconButton(
                  icon: Icon(Icons.settings, color: iconColor),
                  tooltip: "Settings",
                  onPressed: () => _showDashboardSettingsSheet(context),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 16, top: 14),
                child: InkWell(
                  onTap: () {
                    final user = FirebaseAuth.instance.currentUser;
                    if (user != null) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const ProfileScreen(),
                        ),
                      ).then((_) {
                        _refreshUser();
                      });
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const LoginScreen(),
                        ),
                      ).then((_) {
                        _refreshUser();
                      });
                    }
                  },
                  borderRadius: BorderRadius.circular(50),
                  child: CircleAvatar(
                    backgroundColor: avatarBg,
                    child: Icon(Icons.person_outline, color: iconColor),
                  ),
                ),
              ),
            ],
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSabbathCountdownCard(isDark),
                  const SizedBox(height: 14),
                  _buildDailyVerseCard(todayVerse),

                  const SizedBox(height: 32),
                  const AppSectionHeader(title: "Current Study"),

                  asyncQuarterlies.when(
                    data: (quarterlies) {
                      if (quarterlies.isEmpty) {
                        return Text(
                          "No lessons available.",
                          style: TextStyle(color: textColor),
                        );
                      }
                      final currentQuarterly = quarterlies.first;
                      // ✅ 3. USE THE SINGLE CORRECT BUILDER HERE
                      return _buildSabbathSchoolCard(
                        context,
                        currentQuarterly,
                        isDark,
                      );
                    },
                    loading: () => const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20.0),
                        child: CircularProgressIndicator(),
                      ),
                    ),
                    error: (err, stack) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4.0),
                      child: SimpleErrorView(
                        onRetry: () => ref.refresh(quarterlyListProvider),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  const AppSectionHeader(title: "Quick Study"),
                  _buildQuickStudyGrid(context),

                  const SizedBox(height: 16),
                  const AppSectionHeader(title: "More Resources"),
                  _buildMissionQuarterlyTile(context),

                  const SizedBox(height: 16),
                  _buildAliveInJesusTile(context),

                  // ✅ NEW: DONATE CARD SECTION
                  const SizedBox(height: 24),
                  _buildDonateCard(context, isDark),

                  const SizedBox(height: 50),
                ],
              ),
            ),
          ),
        ],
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
                    color: Colors.blueGrey[700],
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
