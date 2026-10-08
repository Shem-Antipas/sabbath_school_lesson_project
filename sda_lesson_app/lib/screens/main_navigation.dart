import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sda_lesson_app/theme/app_colors.dart';

import '../models/book_meta.dart';
import '../models/mission_quarterly.dart';
import '../providers/hymnal_provider.dart';
import '../services/app_resume_state_service.dart';
import '../services/bible_api_service.dart';
import '../services/mission_quarterly_service.dart';
import '../theme/app_transitions.dart';
import 'alive_in_jesus_reader_screen.dart';
import 'dashboard_screen.dart';
import 'devotional_reader_screen.dart';
import 'egw_book_detail_screen.dart';
import 'reader_screen.dart';
import 'bible_reader_screen.dart';
import 'hymn_detail_screen.dart';
import 'study_screen.dart';
import 'library_hub_screen.dart';
import 'downloads_screen.dart';
import 'profile_tab_screen.dart';
import 'mission_quarterly_reader_screen.dart';

class MainNavigation extends ConsumerStatefulWidget {
  final int initialIndex;
  final String? initialLessonIndex;
  final String? initialLessonTitle;
  final String? initialBibleChapterId;
  final String? initialBibleReference;
  final int? initialBibleTargetVerse;
  final AppResumeResource? initialResumeResource;

  const MainNavigation({
    super.key,
    this.initialIndex = 0,
    this.initialLessonIndex,
    this.initialLessonTitle,
    this.initialBibleChapterId,
    this.initialBibleReference,
    this.initialBibleTargetVerse,
    this.initialResumeResource,
  });

  @override
  ConsumerState<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends ConsumerState<MainNavigation> {
  late int _currentIndex;
  bool _initialLessonOpened = false;
  bool _initialBibleOpened = false;
  bool _initialResourceOpened = false;

  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 4).toInt();
    _saveCurrentTab();
    _openInitialLessonIfNeeded();
    _openInitialBibleIfNeeded();
    _openInitialResourceIfNeeded();
  }

  void _saveCurrentTab() {
    unawaited(
      AppResumeStateService.saveTabIndex(_currentIndex).catchError((_) {}),
    );
  }

  void _openInitialLessonIfNeeded() {
    final lessonIndex = widget.initialLessonIndex;
    if (_initialLessonOpened || lessonIndex == null || lessonIndex.isEmpty) {
      return;
    }
    _initialLessonOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _currentIndex = 1);
      _saveCurrentTab();
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        if (!mounted) return;
        final nav = _navigatorKeys[1].currentState;
        if (nav == null) return;
        nav.push(
          AppTransitions.slideUp(
            ReaderScreen(
              lessonIndex: lessonIndex,
              lessonTitle: widget.initialLessonTitle ?? 'Today\'s Lesson',
            ),
          ),
        );
      });
    });
  }

  void _openInitialBibleIfNeeded() {
    final chapterId = widget.initialBibleChapterId;
    final reference = widget.initialBibleReference;
    if (_initialBibleOpened ||
        chapterId == null ||
        chapterId.isEmpty ||
        reference == null ||
        reference.isEmpty ||
        _initialLessonOpened) {
      return;
    }

    _initialBibleOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _currentIndex = 1);
      _saveCurrentTab();
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        if (!mounted) return;
        final nav = _navigatorKeys[1].currentState;
        if (nav == null) return;
        nav.push(
          AppTransitions.slideUp(
            BibleReaderScreen(
              chapterId: chapterId,
              reference: reference,
              targetVerse: widget.initialBibleTargetVerse,
            ),
          ),
        );
      });
    });
  }

  void _openInitialResourceIfNeeded() {
    final resource = widget.initialResumeResource;
    if (_initialResourceOpened ||
        resource == null ||
        _initialLessonOpened ||
        _initialBibleOpened) {
      return;
    }
    _initialResourceOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_openResumeResource(resource));
    });
  }

  Future<void> _openResumeResource(AppResumeResource resource) async {
    try {
      switch (resource.type) {
        case 'lesson':
          _openResumeLesson(resource);
          return;
        case 'bible':
          _openResumeBible(resource);
          return;
        case 'hymn':
          await _openResumeHymn(resource);
          return;
        case 'mission':
          await _openResumeMission(resource);
          return;
        case 'egw':
          _openResumeEgw(resource);
          return;
        case 'devotional':
          _openResumeDevotional(resource);
          return;
        case 'alive_in_jesus':
          _openResumeAliveInJesus(resource);
          return;
        default:
          debugPrint(
            '⚠️ Resume: unknown resource type "${resource.type}" — ignoring.',
          );
      }
    } catch (error, stack) {
      // A failed resume must never break app launch — but it should be
      // visible in the debug console so it can be diagnosed.
      debugPrint('🔴 Resume: failed to open ${resource.type}: $error\n$stack');
    }
  }

  static int _intFromPayload(Object? raw, [int fallback = 0]) {
    if (raw is int) return raw;
    return int.tryParse('${raw ?? ''}') ?? fallback;
  }

  void _openResumeEgw(AppResumeResource resource) {
    final bookId = resource.payload['bookId']?.toString() ?? '';
    if (bookId.isEmpty) return;
    final rawTags = resource.payload['tags'];
    final bookMeta = BookMeta(
      id: bookId,
      title: resource.payload['title']?.toString() ?? '',
      author: resource.payload['author']?.toString() ?? '',
      coverImage: resource.payload['coverImage']?.toString() ?? '',
      filePath: resource.payload['filePath']?.toString() ?? '',
      tags: rawTags is List
          ? rawTags.map((tag) => tag.toString()).toList()
          : const <String>[],
    );
    final chapterIndex = _intFromPayload(
      resource.payload['chapterIndex'],
    ).clamp(0, 100000).toInt();
    _selectResumeTab(2);
    _navigatorKeys[2].currentState?.push(
      MaterialPageRoute(
        builder: (_) => EGWBookDetailScreen(
          bookMeta: bookMeta,
          initialChapterIndex: chapterIndex,
        ),
      ),
    );
  }

  void _openResumeDevotional(AppResumeResource resource) {
    final bookId = resource.payload['bookId']?.toString() ?? '';
    if (bookId.isEmpty) return;
    final day = _intFromPayload(resource.payload['day'], 1).clamp(1, 31).toInt();
    final monthIndex = _intFromPayload(
      resource.payload['monthIndex'],
    ).clamp(0, 11).toInt();
    _selectResumeTab(2);
    _navigatorKeys[2].currentState?.push(
      MaterialPageRoute(
        builder: (_) => DevotionalReaderScreen(
          bookId: bookId,
          bookTitle: resource.payload['bookTitle']?.toString() ?? '',
          coverImagePath:
              resource.payload['coverImagePath']?.toString() ?? '',
          monthIndex: monthIndex,
          monthName: resource.payload['monthName']?.toString() ?? '',
          initialDay: day,
        ),
      ),
    );
  }

  void _openResumeAliveInJesus(AppResumeResource resource) {
    final lessonId = resource.payload['lessonId']?.toString() ?? '';
    if (lessonId.isEmpty) return;
    final page = _intFromPayload(
      resource.payload['page'],
    ).clamp(0, 2000).toInt();
    final rawPdfUrl = resource.payload['pdfUrl']?.toString();
    _selectResumeTab(2);
    _navigatorKeys[2].currentState?.push(
      MaterialPageRoute(
        builder: (_) => AliveInJesusReaderScreen(
          lessonId: lessonId,
          title: resource.payload['title']?.toString() ?? '',
          pdfUrl: rawPdfUrl == null || rawPdfUrl.isEmpty ? null : rawPdfUrl,
          initialPage: page,
        ),
      ),
    );
  }

  void _selectResumeTab(int index) {
    if (!mounted) return;
    final target = index.clamp(0, 4).toInt();
    if (_currentIndex != target) {
      setState(() => _currentIndex = target);
    }
    _saveCurrentTab();
  }

  void _openResumeLesson(AppResumeResource resource) {
    final lessonIndex = resource.payload['lessonIndex']?.toString() ?? '';
    if (lessonIndex.isEmpty) return;
    _selectResumeTab(1);
    _navigatorKeys[1].currentState?.push(
      AppTransitions.slideUp(
        ReaderScreen(
          lessonIndex: lessonIndex,
          lessonTitle: resource.payload['lessonTitle']?.toString() ??
              'Today\'s Lesson',
        ),
      ),
    );
  }

  void _openResumeBible(AppResumeResource resource) {
    final chapterId = resource.payload['chapterId']?.toString() ?? '';
    final reference = resource.payload['reference']?.toString() ?? '';
    if (chapterId.isEmpty || reference.isEmpty) return;
    final versionName = resource.payload['version']?.toString();
    final version = BibleVersion.values.firstWhere(
      (item) => item.name == versionName,
      orElse: () => BibleVersion.nkjv,
    );
    final rawVerse = resource.payload['targetVerse'];
    final targetVerse = rawVerse is int
        ? rawVerse
        : int.tryParse(rawVerse?.toString() ?? '');
    _selectResumeTab(1);
    _navigatorKeys[1].currentState?.push(
      AppTransitions.slideUp(
        BibleReaderScreen(
          chapterId: chapterId,
          reference: reference,
          targetVerse: targetVerse,
          version: version,
        ),
      ),
    );
  }

  Future<void> _openResumeHymn(AppResumeResource resource) async {
    final rawHymnId = resource.payload['hymnId'];
    final hymnId = rawHymnId is int
        ? rawHymnId
        : int.tryParse(rawHymnId?.toString() ?? '');
    if (hymnId == null) return;

    final languageName = resource.payload['language']?.toString();
    final language = HymnLanguage.values.firstWhere(
      (item) => item.name == languageName,
      orElse: () => HymnLanguage.english,
    );
    ref.read(hymnLanguageProvider.notifier).state = language;
    final hymns = await ref.read(allHymnsProvider.future);
    if (!mounted) return;
    final index = hymns.indexWhere((hymn) => hymn.id == hymnId);
    if (index == -1) return;
    _selectResumeTab(2);
    _navigatorKeys[2].currentState?.push(
      MaterialPageRoute(
        builder: (_) => HymnDetailScreen(
          initialHymn: hymns[index],
          allHymns: hymns,
        ),
      ),
    );
  }

  Future<void> _openResumeMission(AppResumeResource resource) async {
    final issue = await _missionIssueFromResumeResource(resource);
    if (!mounted || issue == null) return;
    final rawPage = resource.payload['page'];
    final page = rawPage is int ? rawPage : int.tryParse('$rawPage') ?? 0;
    _selectResumeTab(2);
    _navigatorKeys[2].currentState?.push(
      MaterialPageRoute(
        builder: (_) => MissionQuarterlyReaderScreen(
          issue: issue,
          initialPage: page.clamp(0, 2000).toInt(),
          initialStoryId: resource.payload['storyId']?.toString(),
          openOriginalPdf: resource.payload['openOriginalPdf'] == true,
          openCombinedStoriesPdf:
              resource.payload['openCombinedStoriesPdf'] == true,
        ),
      ),
    );
  }

  Future<MissionQuarterlyIssue?> _missionIssueFromResumeResource(
    AppResumeResource resource,
  ) async {
    final library = await MissionQuarterlyService().fetchLibrary();
    final rawAudience = resource.payload['audience']?.toString();
    final issueId = resource.payload['issueId']?.toString() ?? '';
    final rawYear = resource.payload['year'];
    final rawQuarter = resource.payload['quarter'];
    final year = rawYear is int ? rawYear : int.tryParse('$rawYear');
    final quarter = rawQuarter is int
        ? rawQuarter
        : int.tryParse('$rawQuarter');
    final audience = MissionQuarterlyAudience.values.firstWhere(
      (item) => item.name == rawAudience,
      orElse: () => MissionQuarterlyAudience.adultYouth,
    );
    final issues = library[audience] ?? const <MissionQuarterlyIssue>[];
    for (final issue in issues) {
      if (issue.effectiveId == issueId ||
          (issue.year == year && issue.quarter == quarter)) {
        return issue;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final audioState = ref.watch(audioProvider);

    return WillPopScope(
      onWillPop: () async {
        final isFirstRouteInCurrentTab = !await _navigatorKeys[_currentIndex]
            .currentState!
            .maybePop();
        return isFirstRouteInCurrentTab;
      },
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: [
            _buildTab(0, const DashboardScreen()),
            _buildTab(1, const StudyScreen()),
            _buildTab(2, const LibraryHubScreen()),
            _buildTab(3, const DownloadsScreen()),
            _buildTab(4, const ProfileTabScreen()),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (audioState.currentHymn != null)
              _GlobalHymnMiniPlayer(audioState: audioState),
            NavigationBar(
              selectedIndex: _currentIndex,
              backgroundColor: theme.navigationBarTheme.backgroundColor,
              indicatorColor:
                  theme.navigationBarTheme.indicatorColor ??
                  colorScheme.primary.withValues(alpha: 0.15),
              height: 74,
              onDestinationSelected: (index) {
                if (_currentIndex == index) {
                  _navigatorKeys[index].currentState!.popUntil(
                    (route) => route.isFirst,
                  );
                } else {
                  setState(() => _currentIndex = index);
                  _saveCurrentTab();
                }
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.explore_outlined),
                  selectedIcon: Icon(Icons.explore),
                  label: 'Study',
                ),
                NavigationDestination(
                  icon: Icon(Icons.local_library_outlined),
                  selectedIcon: Icon(Icons.local_library),
                  label: 'Library',
                ),
                NavigationDestination(
                  icon: Icon(Icons.download_for_offline_outlined),
                  selectedIcon: Icon(Icons.download_for_offline),
                  label: 'Downloads',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded),
                  selectedIcon: Icon(Icons.person_rounded),
                  label: 'Profile',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTab(int index, Widget rootPage) {
    return Navigator(
      key: _navigatorKeys[index],
      onGenerateRoute: (routeSettings) {
        return MaterialPageRoute(builder: (context) => rootPage);
      },
    );
  }
}

class _GlobalHymnMiniPlayer extends ConsumerWidget {
  final AudioState audioState;

  const _GlobalHymnMiniPlayer({required this.audioState});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hymn = audioState.currentHymn;
    if (hymn == null) return const SizedBox.shrink();
    final isDark = theme.brightness == Brightness.dark;
    final appColors = Theme.of(context).extension<AppColors>();
    final playerColor = isDark ? const Color(0xFF07111F) : Colors.white;
    final borderColor = isDark
        ? appColors!.border.withValues(alpha: 0.72)
        : const Color(0xFFD8E6FF);
    final progressColor = appColors!.accent;
    final controlColor = appColors.accent;

    final hasDuration = audioState.duration.inMilliseconds > 0;
    final progress = hasDuration
        ? (audioState.position.inMilliseconds /
                  audioState.duration.inMilliseconds)
              .clamp(0.0, 1.0)
              .toDouble()
        : 0.0;

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: playerColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  color: progressColor,
                  backgroundColor: isDark
                      ? Colors.white.withValues(alpha: 0.12)
                      : appColors.border,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: LinearGradient(
                            colors: [appColors.accent, appColors.accent.withValues(alpha: 0.7)],
                          ),
                        ),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hymn.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : appColors.accent,
                              ),
                            ),
                            Text(
                              'Hymns • #${hymn.id}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.68)
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: audioState.isPlaying ? 'Pause' : 'Play',
                        onPressed: () =>
                            ref.read(audioProvider.notifier).togglePlay(),
                        style: IconButton.styleFrom(
                          backgroundColor: controlColor,
                          foregroundColor: Colors.white,
                          fixedSize: const Size(46, 46),
                        ),
                        icon: Icon(
                          audioState.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Stop hymn',
                        onPressed: () =>
                            ref.read(audioProvider.notifier).stop(),
                        style: IconButton.styleFrom(
                          foregroundColor: isDark
                              ? Colors.white
                              : const Color(0xFF334155),
                          fixedSize: const Size(44, 44),
                        ),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
