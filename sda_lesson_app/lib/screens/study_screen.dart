import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../models/book_meta.dart';
import '../models/lesson.dart';
import '../models/quarterly.dart';
import '../providers/data_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_transitions.dart';
import '../theme/app_theme.dart';
import '../utils/egw_cover_resolver.dart';
import '../utils/special_quarterly_selector.dart';
import 'alive_in_jesus_reader_screen.dart';
import 'alive_in_jesus_screen.dart';
import 'bible_screen.dart';
import 'devotional_daily_list_screen.dart';
import 'devotionals_library_screen.dart';
import 'egw_library_screen.dart';
import 'egw_toc_screen.dart';
import 'hymnal_screen.dart';
import 'lesson_list_screen.dart';
import 'mission_quarterly_library_screen.dart';

final _monthlyGuidedBooksProvider =
    FutureProvider<List<_MonthlyBookRecommendation>>((ref) async {
      ref.watch(_guidedPathCacheChangesProvider);
      final now = DateTime.now();
      final recommendations = <_MonthlyBookRecommendation>[];
      final egwBooks = <BookMeta>[];
      final devotionalBooks = <_CachedDevotionalBook>[];

      try {
        final egwBox = await Hive.openBox('devotionals_cache');
        final raw = egwBox.get('egw_library_books_en_v1');
        final decoded = _decodeCachedList(raw);
        egwBooks.addAll(
          decoded
              .whereType<Map>()
              .map((item) {
                final data = Map<String, dynamic>.from(item);
                final code = (data['code'] ?? '').toString();
                return BookMeta(
                  id: (data['book_id'] ?? data['id'] ?? '').toString(),
                  title: (data['title'] ?? 'EGW Book').toString(),
                  author: 'Ellen G. White',
                  coverImage: EgwCoverResolver.resolve(
                    bookId: (data['book_id'] ?? data['id'] ?? '').toString(),
                    code: code,
                  ),
                  filePath: '',
                  tags: [if (code.isNotEmpty) code],
                );
              })
              .where(
                (book) => book.id.isNotEmpty && book.title.trim().isNotEmpty,
              )
              .toList(),
        );

        if (egwBooks.isNotEmpty) {
          final first = egwBooks[(now.month - 1) % egwBooks.length];
          recommendations.add(
            _MonthlyBookRecommendation.egw(
              title: first.title,
              subtitle: 'Monthly EGW reading path',
              coverAsset: first.coverImage,
              book: first,
            ),
          );
          if (egwBooks.length > 1) {
            final second = egwBooks[(now.month + 4) % egwBooks.length];
            recommendations.add(
              _MonthlyBookRecommendation.egw(
                title: second.title,
                subtitle: 'Companion Spirit of Prophecy reading',
                coverAsset: second.coverImage,
                book: second,
              ),
            );
          }
        }
      } catch (_) {
        // Recommendations should never block the Study tab.
      }

      try {
        final devotionalBox = await Hive.openBox('library_list_box');
        final raw = devotionalBox.get('cached_devotional_books_list');
        final decoded = _decodeCachedList(raw);
        devotionalBooks.addAll(
          decoded
              .whereType<Map>()
              .map((item) {
                final data = Map<String, dynamic>.from(item);
                final code = (data['code'] ?? '').toString();
                return _CachedDevotionalBook(
                  id: (data['id'] ?? data['book_id'] ?? '').toString(),
                  title: (data['title'] ?? 'Devotional').toString(),
                  code: code,
                  coverAsset: _devotionalCoverAsset(code),
                );
              })
              .where(
                (book) => book.id.isNotEmpty && book.title.trim().isNotEmpty,
              )
              .toList(),
        );

        if (devotionalBooks.isNotEmpty) {
          final selected =
              devotionalBooks[(now.month + 1) % devotionalBooks.length];
          recommendations.add(
            _MonthlyBookRecommendation.devotional(
              title: selected.title,
              subtitle: DateFormat('MMMM').format(now),
              coverAsset: selected.coverAsset,
              book: selected,
              monthIndex: now.month,
              monthName: DateFormat('MMMM').format(now),
            ),
          );
        }
      } catch (_) {
        // Keep the section graceful if the devotional cache is unavailable.
      }

      final usedTitles = recommendations
          .map((item) => item.title.trim().toLowerCase())
          .toSet();
      final monthName = DateFormat('MMMM').format(now);

      for (var i = 0; recommendations.length < 4 && i < egwBooks.length; i++) {
        final book = egwBooks[(now.month + 8 + i) % egwBooks.length];
        if (!usedTitles.add(book.title.trim().toLowerCase())) continue;
        recommendations.add(
          _MonthlyBookRecommendation.egw(
            title: book.title,
            subtitle: i.isEven
                ? '$monthName Spirit of Prophecy focus'
                : 'Recommended EGW companion book',
            coverAsset: book.coverImage,
            book: book,
          ),
        );
      }

      for (
        var i = 0;
        recommendations.length < 4 && i < devotionalBooks.length;
        i++
      ) {
        final book =
            devotionalBooks[(now.month + 5 + i) % devotionalBooks.length];
        if (!usedTitles.add(book.title.trim().toLowerCase())) continue;
        recommendations.add(
          _MonthlyBookRecommendation.devotional(
            title: book.title,
            subtitle: '$monthName devotional path',
            coverAsset: book.coverAsset,
            book: book,
            monthIndex: now.month,
            monthName: monthName,
          ),
        );
      }

      return recommendations.take(4).toList();
    });

final _guidedPathCacheChangesProvider = StreamProvider<int>((ref) async* {
  var version = 0;
  yield version;

  final controller = StreamController<int>();
  final egwBox = await Hive.openBox('devotionals_cache');
  final devotionalBox = await Hive.openBox('library_list_box');

  void bump(_) {
    if (!controller.isClosed) controller.add(++version);
  }

  final egwSub = egwBox.watch(key: 'egw_library_books_en_v1').listen(bump);
  final devotionalSub = devotionalBox
      .watch(key: 'cached_devotional_books_list')
      .listen(bump);

  ref.onDispose(() {
    egwSub.cancel();
    devotionalSub.cancel();
    controller.close();
  });

  yield* controller.stream;
});

final _activeAdultQuarterlyProvider = FutureProvider.autoDispose<Quarterly?>((
  ref,
) async {
  final quarterlies = await ref.watch(quarterlyListProvider.future);
  final standardAdultQuarterlies = quarterlies
      .where(_isStandardAdultQuarterly)
      .toList();
  final dateFormat = DateFormat('dd/MM/yyyy');
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  for (final quarterly in standardAdultQuarterlies) {
    try {
      final lessons = await ref
          .watch(lessonListProvider(quarterly.id).future)
          .timeout(const Duration(seconds: 8));
      if (_findLessonForDate(lessons, today, dateFormat) != null) {
        return quarterly;
      }
    } catch (e) {
      debugPrint('Study hero skipped quarterly ${quarterly.id}: $e');
    }
  }

  return _calendarAdultQuarterly(standardAdultQuarterlies) ??
      (standardAdultQuarterlies.isNotEmpty
          ? standardAdultQuarterlies.first
          : null);
});

final _activeSpecialQuarterlyProvider = FutureProvider.autoDispose
    .family<Quarterly?, String>((ref, kind) async {
      final quarterlies = await ref.watch(quarterlyListProvider.future);
      List<Quarterly> youthQuarterlies = const <Quarterly>[];
      try {
        youthQuarterlies = await ref.watch(
          aliveInJesusResourcesProvider.future,
        );
      } catch (e) {
        debugPrint('Study special hero youth feed skipped: $e');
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
              .timeout(const Duration(seconds: 8));
          if (_findLessonForDate(lessons, today, dateFormat) != null) {
            return quarterly;
          }
        } catch (e) {
          debugPrint(
            'Study special hero skipped quarterly ${quarterly.id}: $e',
          );
        }
      }

      return selectBestSpecialQuarterly(candidates, kind) ?? candidates.first;
    });

List<dynamic> _decodeCachedList(dynamic raw) {
  if (raw is List) return raw;
  if (raw is String && raw.trim().isNotEmpty) {
    final decoded = jsonDecode(raw);
    if (decoded is List) return decoded;
  }
  return const [];
}

String _devotionalCoverAsset(String code) {
  const aliases = {
    'CTR': 'CTr.jpg',
    'MAR': 'Mar.jpg',
    'RR': 'RRe.jpg',
    'RRE': 'RRe.jpg',
    'SDG': 'SD.jpg',
    'JNAN': 'JNN.jpg',
  };
  final normalized = code.trim().toUpperCase();
  if (normalized.isEmpty) return 'assets/Images/egw.png';
  return 'assets/Images/egw/${aliases[normalized] ?? '$normalized.jpg'}';
}

bool _isStandardAdultQuarterly(Quarterly quarterly) {
  return RegExp(r'^\d{4}-\d{2}$').hasMatch(_quarterlySlug(quarterly.id));
}

String _quarterlySlug(String quarterlyId) {
  final clean = quarterlyId.replaceAll('quarterlies/', '').trim();
  if (clean.contains('/')) return clean.split('/').last;
  return clean;
}

Quarterly? _calendarAdultQuarterly(List<Quarterly> quarterlies) {
  final now = DateTime.now();
  final currentQuarter = ((now.month - 1) ~/ 3) + 1;
  final currentSlug =
      '${now.year}-${currentQuarter.toString().padLeft(2, '0')}';

  for (final quarterly in quarterlies) {
    if (_quarterlySlug(quarterly.id) == currentSlug) {
      return quarterly;
    }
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
    } catch (_) {
      // Some resources do not expose standard date ranges.
    }
  }
  return null;
}

class StudyScreen extends ConsumerStatefulWidget {
  const StudyScreen({super.key});

  @override
  ConsumerState<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends ConsumerState<StudyScreen> {
  bool _openingYouthLesson = false;

  static String _quarterlySubtitle(Quarterly? quarterly, String fallback) {
    final value = quarterly?.description.trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  static Widget _quarterlyLessonDestination(
    Quarterly? quarterly,
    String fallbackTitle,
  ) {
    if (quarterly == null) return const AliveInJesusScreen();
    return LessonListScreen(
      quarterlyId: quarterly.id,
      quarterlyTitle: quarterly.title.trim().isEmpty
          ? fallbackTitle
          : quarterly.title,
    );
  }

  static double _currentLessonWeekProgress() {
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

  Future<void> _openCurrentYouthPdfLesson(
    Quarterly? quarterly,
    String fallbackTitle,
  ) async {
    if (quarterly == null) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AliveInJesusScreen()),
      );
      return;
    }

    if (_openingYouthLesson) return;
    setState(() => _openingYouthLesson = true);

    try {
      final lessons = await ref.read(lessonListProvider(quarterly.id).future);
      final matchedLesson =
          _currentLessonFromDates(lessons) ??
          (lessons.isNotEmpty ? lessons.first : null);

      if (!mounted) return;

      if (matchedLesson == null) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => LessonListScreen(
              quarterlyId: quarterly.id,
              quarterlyTitle: quarterly.title.trim().isEmpty
                  ? fallbackTitle
                  : quarterly.title,
            ),
          ),
        );
        return;
      }

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AliveInJesusReaderScreen(
            lessonId: _lessonOnlyIndex(quarterly, matchedLesson, 0),
            title: matchedLesson.title.trim().isEmpty
                ? fallbackTitle
                : matchedLesson.title,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Study youth lesson open failed: $e');
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LessonListScreen(
            quarterlyId: quarterly.id,
            quarterlyTitle: quarterly.title.trim().isEmpty
                ? fallbackTitle
                : quarterly.title,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingYouthLesson = false);
    }
  }

  Lesson? _currentLessonFromDates(List<Lesson> lessons) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateFormat = DateFormat('dd/MM/yyyy');

    for (final lesson in lessons) {
      try {
        final start = dateFormat.parse(lesson.startDate);
        final end = dateFormat.parse(lesson.endDate);
        if ((today.isAtSameMomentAs(start) || today.isAfter(start)) &&
            (today.isAtSameMomentAs(end) || today.isBefore(end))) {
          return lesson;
        }
      } catch (_) {
        // Some PDF-style resources do not include standard day ranges.
      }
    }
    return null;
  }

  String _lessonOnlyIndex(Quarterly quarterly, Lesson lesson, int index) {
    final lang = ref.read(languageProvider);
    final qid = quarterly.id.contains('/')
        ? quarterly.id.split('/').last
        : quarterly.id;
    final rawLessonId = lesson.id.trim().isEmpty ? '${index + 1}' : lesson.id;
    final lessonId = rawLessonId.contains('/')
        ? rawLessonId.split('/').last
        : rawLessonId;
    return '$lang/$qid/${lessonId.padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final background = appColors!.background;
    final foreground = isDark ? Colors.white : const Color(0xFF111827);
    final adultQuarterlies = ref.watch(quarterlyListProvider).valueOrNull ?? [];
    final standardAdultQuarterlies = adultQuarterlies
        .where(_isStandardAdultQuarterly)
        .toList();
    final activeAdultAsync = ref.watch(_activeAdultQuarterlyProvider);
    final youthQuarterlies =
        ref.watch(aliveInJesusResourcesProvider).valueOrNull ?? [];
    final activeAdult =
        activeAdultAsync.valueOrNull ??
        _calendarAdultQuarterly(standardAdultQuarterlies) ??
        (standardAdultQuarterlies.isNotEmpty
            ? standardAdultQuarterlies.first
            : null);
    final combinedQuarterlies = <Quarterly>[
      ...adultQuarterlies,
      ...youthQuarterlies,
    ];
    final adultSpecialCandidates = adultQuarterlies
        .whereType<Quarterly>()
        .toList();
    final combinedSpecialCandidates = combinedQuarterlies
        .whereType<Quarterly>()
        .toList();
    final activeInverse =
        ref.watch(_activeSpecialQuarterlyProvider('inverse')).valueOrNull ??
        selectBestSpecialQuarterly(adultSpecialCandidates, 'inverse') ??
        (adultSpecialCandidates.isNotEmpty
            ? adultSpecialCandidates.first
            : null);
    final cornerstone =
        ref.watch(_activeSpecialQuarterlyProvider('cornerstone')).valueOrNull ??
        selectBestSpecialQuarterly(combinedSpecialCandidates, 'cornerstone') ??
        (combinedSpecialCandidates.isNotEmpty
            ? combinedSpecialCandidates.first
            : null);
    final realtime =
        ref.watch(_activeSpecialQuarterlyProvider('realtime')).valueOrNull ??
        selectBestSpecialQuarterly(combinedSpecialCandidates, 'realtime') ??
        (combinedSpecialCandidates.isNotEmpty
            ? combinedSpecialCandidates.first
            : null);
    final weekProgress = _currentLessonWeekProgress();
    final activeAdultDestination = _quarterlyLessonDestination(
      activeAdult,
      'Sabbath School',
    );
    final activeInverseDestination = _quarterlyLessonDestination(
      activeInverse,
      'InVerse',
    );
    final monthlyGuidedBooks = ref.watch(_monthlyGuidedBooksProvider);

    final journeyCards = [
      _StudyExperience(
        label: 'Sabbath School Journey',
        title: activeAdult?.title ?? 'Walk through this week\'s lesson',
        subtitle: _quarterlySubtitle(
          activeAdult,
          'Read, reflect, and open original study resources.',
        ),
        icon: Icons.menu_book_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: activeAdult?.fullCoverUrl ?? '',
        gradient: [appColors.accent.withValues(alpha: 0.5), appColors.accent],
        destination: activeAdultDestination,
      ),
      _StudyExperience(
        label: 'Guided Bible Study',
        title: 'Follow Scripture references',
        subtitle: 'Search chapters, compare versions, and study deeply.',
        icon: Icons.auto_stories_rounded,
        imageAsset: 'assets/Images/bible.png',
        gradient: [appColors.surface, appColors.accent],
        destination: const BibleScreen(),
      ),
      _StudyExperience(
        label: 'InVerse',
        title: activeInverse?.title ?? 'Young Adult Bible Study',
        subtitle: _quarterlySubtitle(
          activeInverse,
          'Reflective study for young adults and small groups.',
        ),
        icon: Icons.menu_book_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: activeInverse?.fullCoverUrl ?? '',
        gradient: [appColors.surface, appColors.accent],
        destination: activeInverseDestination,
      ),
      const _StudyExperience(
        label: 'Devotional Experience',
        title: 'Quiet daily reflection',
        subtitle: 'Open a devotional and continue your daily rhythm.',
        icon: Icons.local_florist_rounded,
        imageAsset: 'assets/Images/devotionals/ag_cover.png',
        gradient: [Color(0xFF5C2E46), Color(0xFFCE7F5C)],
        destination: DevotionalsLibraryScreen(),
      ),
    ];

    final recommendations = [
      _StudyExperience(
        label: 'Youth Lesson',
        title: cornerstone?.title ?? 'Cornerstone Connections',
        subtitle: _quarterlySubtitle(
          cornerstone,
          'Open the current week\'s PDF-style youth lesson.',
        ),
        icon: Icons.foundation_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: cornerstone?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF743B32), Color(0xFFE19B4D)],
        destination: _quarterlyLessonDestination(
          cornerstone,
          'Cornerstone Connections',
        ),
        onTap: () =>
            _openCurrentYouthPdfLesson(cornerstone, 'Cornerstone Connections'),
      ),
      _StudyExperience(
        label: 'Youth Lesson',
        title: realtime?.title ?? 'Real Time Faith',
        subtitle: _quarterlySubtitle(
          realtime,
          'Open the current week\'s practical faith lesson.',
        ),
        icon: Icons.bolt_rounded,
        imageAsset: 'assets/Images/lesson.png',
        imageUrl: realtime?.fullCoverUrl ?? '',
        gradient: const [Color(0xFF0F4C5C), Color(0xFF00A896)],
        destination: _quarterlyLessonDestination(realtime, 'Real Time Faith'),
        onTap: () => _openCurrentYouthPdfLesson(realtime, 'Real Time Faith'),
      ),
      const _StudyExperience(
        label: 'Spirit of Prophecy',
        title: 'EGW Writings',
        subtitle: 'Read, search, and revisit highlights.',
        icon: Icons.library_books_rounded,
        imageAsset: 'assets/Images/egw.png',
        gradient: [Color(0xFF49307D), Color(0xFF8D5FE8)],
        destination: EGWLibraryScreen(),
      ),
      const _StudyExperience(
        label: 'Worship',
        title: 'Hymns',
        subtitle: 'Sing, present, and listen to MIDI hymns.',
        icon: Icons.music_note_rounded,
        imageAsset: 'assets/Images/hymns.png',
        gradient: [Color(0xFF7A2E49), Color(0xFFE08A46)],
        destination: HymnalScreen(),
      ),
      const _StudyExperience(
        label: 'Global Mission',
        title: 'Mission Stories',
        subtitle: 'Adult, youth, and children mission quarterlies.',
        icon: Icons.public_rounded,
        imageAsset: 'assets/Images/mission-stories.png',
        gradient: [Color(0xFF0F4C5C), Color(0xFF00A896)],
        destination: MissionQuarterlyLibraryScreen(),
      ),
      const _StudyExperience(
        label: 'Kids & Youth',
        title: 'Alive in Jesus',
        subtitle: 'Primary, Kindergarten, Beginner, and youth lessons.',
        icon: Icons.child_care_rounded,
        imageAsset: 'assets/Images/kids-&-youth.png',
        gradient: [Color(0xFF274060), Color(0xFF78C6A3)],
        destination: AliveInJesusScreen(),
      ),
    ];

    return Scaffold(
      backgroundColor: background,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            elevation: 0,
            backgroundColor: background,
            foregroundColor: foreground,
            expandedHeight: 158,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsetsDirectional.only(
                start: 24,
                bottom: 18,
              ),
              title: Text(
                'Study',
                style: GoogleFonts.poppins(
                  fontWeight: FontWeight.w800,
                  color: foreground,
                ),
              ),
              background: _AmbientHeader(isDark: isDark),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
            sliver: SliverList(
              delegate: SliverChildListDelegate.fixed([
                _ExperienceHero(
                  data: journeyCards.first,
                  progress: weekProgress,
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Continue Studying',
                  subtitle: 'Pick up the thread of your current study rhythm.',
                ),
                const SizedBox(height: 12),
                _ActionCard(
                  title: activeAdult?.title ?? 'Today\'s Lesson',
                  subtitle: 'Read • Study • Reflect • Pray',
                  icon: Icons.lightbulb_rounded,
                  imageAsset: 'assets/Images/lesson.png',
                  imageUrl: activeAdult?.fullCoverUrl ?? '',
                  destination: activeAdultDestination,
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Guided Paths',
                  subtitle:
                      'Monthly EGW and devotional recommendations for steady growth.',
                ),
                const SizedBox(height: 12),
                monthlyGuidedBooks.when(
                  data: (books) {
                    if (books.isEmpty) {
                      return SizedBox(
                        height: 210,
                        child: _EmptyMonthlyPathCard(
                          onOpenLibrary: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const EGWLibraryScreen(),
                            ),
                          ),
                        ),
                      );
                    }
                    return SizedBox(
                      height: 210,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: books.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 14),
                        itemBuilder: (context, index) =>
                            _HorizontalExperienceCard(
                              data: books[index].toStudyExperience(),
                            ),
                      ),
                    );
                  },
                  loading: () => const SizedBox(
                    height: 210,
                    child: Row(
                      children: [
                        _HorizontalPathSkeleton(),
                        SizedBox(width: 14),
                        _HorizontalPathSkeleton(),
                      ],
                    ),
                  ),
                  error: (_, __) => SizedBox(
                    height: 210,
                    child: _EmptyMonthlyPathCard(
                      onOpenLibrary: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const EGWLibraryScreen(),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const _SectionTitle(
                  title: 'Recommended Studies',
                  subtitle:
                      'Resources that support today\'s spiritual journey.',
                ),
                const SizedBox(height: 10),
                for (final item in recommendations) ...[
                  _RecommendationTile(data: item),
                  const SizedBox(height: 12),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _StudyExperience {
  final String label;
  final String title;
  final String subtitle;
  final IconData icon;
  final String imageAsset;
  final String imageUrl;
  final List<Color> gradient;
  final Widget destination;
  final VoidCallback? onTap;

  const _StudyExperience({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.imageAsset,
    this.imageUrl = '',
    required this.gradient,
    required this.destination,
    this.onTap,
  });
}

class _CachedDevotionalBook {
  final String id;
  final String title;
  final String code;
  final String coverAsset;

  const _CachedDevotionalBook({
    required this.id,
    required this.title,
    required this.code,
    required this.coverAsset,
  });
}

class _MonthlyBookRecommendation {
  final String label;
  final String title;
  final String subtitle;
  final String coverAsset;
  final IconData icon;
  final List<Color> gradient;
  final Widget destination;

  const _MonthlyBookRecommendation._({
    required this.label,
    required this.title,
    required this.subtitle,
    required this.coverAsset,
    required this.icon,
    required this.gradient,
    required this.destination,
  });

  factory _MonthlyBookRecommendation.egw({
    required String title,
    required String subtitle,
    required String coverAsset,
    required BookMeta book,
  }) {
    return _MonthlyBookRecommendation._(
      label: 'EGW Monthly Reading',
      title: title,
      subtitle: subtitle,
      coverAsset: coverAsset,
      icon: Icons.library_books_rounded,
      gradient: const [Color(0xFF3B2C24), Color(0xFF9D7049)],
      destination: EGWTableOfContentsScreen(bookMeta: book),
    );
  }

  factory _MonthlyBookRecommendation.devotional({
    required String title,
    required String subtitle,
    required String coverAsset,
    required _CachedDevotionalBook book,
    required int monthIndex,
    required String monthName,
  }) {
    return _MonthlyBookRecommendation._(
      label: 'Devotional This Month',
      title: title,
      subtitle: subtitle,
      coverAsset: coverAsset,
      icon: Icons.local_florist_rounded,
      gradient: const [Color(0xFF5C2E46), Color(0xFFCE7F5C)],
      destination: DevotionalDailyListScreen(
        bookId: book.id,
        bookTitle: book.title,
        coverImagePath: coverAsset,
        monthIndex: monthIndex,
        monthName: monthName,
      ),
    );
  }

  _StudyExperience toStudyExperience() {
    return _StudyExperience(
      label: label,
      title: title,
      subtitle: subtitle,
      icon: icon,
      imageAsset: coverAsset,
      gradient: gradient,
      destination: destination,
    );
  }
}

class _AmbientHeader extends StatelessWidget {
  final bool isDark;

  const _AmbientHeader({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final appColors = Theme.of(context).extension<AppColors>();
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [appColors!.background, appColors.surface],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
        Positioned(
          top: 12,
          right: -34,
          child: Container(
            width: 178,
            height: 178,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: appColors.accent.withValues(alpha: 0.16),
              boxShadow: [
                BoxShadow(
                  color: appColors.accent.withValues(alpha: 0.22),
                  blurRadius: 80,
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 56,
          child: Text(
            'Guided experiences for lessons, Scripture, worship, and mission.',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.poppins(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.62),
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;

  const _SectionTitle({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: GoogleFonts.poppins(
            fontSize: 12,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
          ),
        ),
      ],
    );
  }
}

class _ExperienceHero extends StatelessWidget {
  final _StudyExperience data;
  final double progress;

  const _ExperienceHero({required this.data, required this.progress});

  @override
  Widget build(BuildContext context) {
    return _OpenResourceInk(
      destination: data.destination,
      onTap: data.onTap,
      borderRadius: 32,
      child: Container(
        height: 252,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          boxShadow: [
            BoxShadow(
              color: data.gradient.last.withValues(alpha: 0.25),
              blurRadius: 34,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(32),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _StudyCoverImage(data: data),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.18),
                      data.gradient.first.withValues(alpha: 0.72),
                      Colors.black.withValues(alpha: 0.82),
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _GlassIcon(icon: data.icon),
                        const SizedBox(width: 10),
                        Text(
                          data.label,
                          style: GoogleFonts.poppins(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 24,
                        height: 1.08,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      data.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.76),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 7,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed:
                              data.onTap ??
                              () => Navigator.push(
                                context,
                                AppTransitions.slideUp(data.destination),
                              ),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTokens.accentGoldFor(Theme.of(context).brightness),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 11,
                            ),
                          ),
                          child: const Text('Continue'),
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
}

class _ActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String imageAsset;
  final String imageUrl;
  final Widget destination;

  const _ActionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.imageAsset,
    this.imageUrl = '',
    required this.destination,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return _OpenResourceInk(
      destination: destination,
      borderRadius: 26,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.075)
              : Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.1 : 0.5),
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _StudyActionCoverImage(
                      imageAsset: imageAsset,
                      imageUrl: imageUrl,
                      icon: icon,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.22),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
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
            Icon(
              Icons.arrow_forward_ios_rounded,
              size: 16,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.48),
            ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalExperienceCard extends StatelessWidget {
  final _StudyExperience data;

  const _HorizontalExperienceCard({required this.data});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      child: _OpenResourceInk(
        destination: data.destination,
        onTap: data.onTap,
        borderRadius: 28,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _StudyCoverImage(data: data),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      data.gradient.first.withValues(alpha: 0.38),
                      data.gradient.last.withValues(alpha: 0.88),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _GlassIcon(icon: data.icon),
                    const Spacer(),
                    Text(
                      data.label,
                      style: GoogleFonts.poppins(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      data.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 18,
                        height: 1.14,
                        fontWeight: FontWeight.w700,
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

class _RecommendationTile extends StatelessWidget {
  final _StudyExperience data;

  const _RecommendationTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return _OpenResourceInk(
      destination: data.destination,
      onTap: data.onTap,
      borderRadius: 24,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.white.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.48),
          ),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 58,
                height: 58,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _StudyActionCoverImage(
                      imageAsset: data.imageAsset,
                      imageUrl: data.imageUrl,
                      icon: data.icon,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            data.gradient.first.withValues(alpha: 0.08),
                            data.gradient.last.withValues(alpha: 0.46),
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.label,
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.title,
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.46),
            ),
          ],
        ),
      ),
    );
  }
}

class _HorizontalPathSkeleton extends StatelessWidget {
  const _HorizontalPathSkeleton();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final glow = isDark
        ? Colors.white.withValues(alpha: 0.13)
        : Colors.black.withValues(alpha: 0.09);

    return Container(
      width: 230,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: glow,
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          const Spacer(),
          Container(
            height: 10,
            width: 94,
            decoration: BoxDecoration(
              color: glow,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            height: 16,
            width: double.infinity,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 16,
            width: 150,
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyMonthlyPathCard extends StatelessWidget {
  final VoidCallback onOpenLibrary;

  const _EmptyMonthlyPathCard({required this.onOpenLibrary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [appColors!.surface, appColors.accent],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(Icons.local_library_rounded, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Open EGW or Devotionals once to seed your monthly path.',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.76),
              ),
            ),
          ),
          TextButton(onPressed: onOpenLibrary, child: const Text('Open')),
        ],
      ),
    );
  }
}

class _StudyCoverImage extends StatelessWidget {
  final _StudyExperience data;

  const _StudyCoverImage({required this.data});

  @override
  Widget build(BuildContext context) {
    final url = data.imageUrl.trim();
    if (url.startsWith('http')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: data.gradient),
            ),
          );
        },
        errorBuilder: (_, __, ___) => _AssetOrGradientCover(data: data),
      );
    }
    return _AssetOrGradientCover(data: data);
  }
}

class _AssetOrGradientCover extends StatelessWidget {
  final _StudyExperience data;

  const _AssetOrGradientCover({required this.data});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      data.imageAsset,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: data.gradient),
        ),
      ),
    );
  }
}

class _StudyActionCoverImage extends StatelessWidget {
  final String imageAsset;
  final String imageUrl;
  final IconData icon;

  const _StudyActionCoverImage({
    required this.imageAsset,
    required this.imageUrl,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget fallback() {
      return Image.asset(
        imageAsset,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: theme.colorScheme.primary.withValues(alpha: 0.14),
          child: Icon(icon, color: theme.colorScheme.primary),
        ),
      );
    }

    final url = imageUrl.trim();
    if (!url.startsWith('http')) return fallback();
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback(),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return Container(
          color: theme.colorScheme.primary.withValues(alpha: 0.14),
          child: Icon(icon, color: theme.colorScheme.primary),
        );
      },
    );
  }
}

class _GlassIcon extends StatelessWidget {
  final IconData icon;

  const _GlassIcon({required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Icon(icon, color: Colors.white, size: 21),
    );
  }
}

class _OpenResourceInk extends StatefulWidget {
  final Widget child;
  final Widget destination;
  final double borderRadius;
  final VoidCallback? onTap;

  const _OpenResourceInk({
    required this.child,
    required this.destination,
    required this.borderRadius,
    this.onTap,
  });

  @override
  State<_OpenResourceInk> createState() => _OpenResourceInkState();
}

class _OpenResourceInkState extends State<_OpenResourceInk> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () {
            if (widget.onTap != null) {
              widget.onTap!();
              return;
            }
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => widget.destination),
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
