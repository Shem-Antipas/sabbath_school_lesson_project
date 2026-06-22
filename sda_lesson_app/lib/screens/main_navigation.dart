import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/hymnal_provider.dart';
import 'dashboard_screen.dart';
import 'reader_screen.dart';
import 'bible_reader_screen.dart';
import 'study_screen.dart';
import 'library_hub_screen.dart';
import 'downloads_screen.dart';
import 'profile_tab_screen.dart';

class MainNavigation extends ConsumerStatefulWidget {
  final int initialIndex;
  final String? initialLessonIndex;
  final String? initialLessonTitle;
  final String? initialBibleChapterId;
  final String? initialBibleReference;
  final int? initialBibleTargetVerse;

  const MainNavigation({
    super.key,
    this.initialIndex = 0,
    this.initialLessonIndex,
    this.initialLessonTitle,
    this.initialBibleChapterId,
    this.initialBibleReference,
    this.initialBibleTargetVerse,
  });

  @override
  ConsumerState<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends ConsumerState<MainNavigation> {
  static const String _lastTabKey = 'main_navigation_last_tab_index';
  late int _currentIndex;
  bool _initialLessonOpened = false;
  bool _initialBibleOpened = false;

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
    _currentIndex = widget.initialIndex.clamp(0, 4);
    _persistCurrentIndex();
    _openInitialLessonIfNeeded();
    _openInitialBibleIfNeeded();
  }

  Future<void> _persistCurrentIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastTabKey, _currentIndex);
    } catch (_) {
      // Navigation state is a convenience cache; failure should not block UI.
    }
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
      _persistCurrentIndex();
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        if (!mounted) return;
        final nav = _navigatorKeys[1].currentState;
        if (nav == null) return;
        nav.push(
          MaterialPageRoute(
            builder: (_) => ReaderScreen(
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
      _persistCurrentIndex();
      Future<void>.delayed(const Duration(milliseconds: 50), () {
        if (!mounted) return;
        final nav = _navigatorKeys[1].currentState;
        if (nav == null) return;
        nav.push(
          MaterialPageRoute(
            builder: (_) => BibleReaderScreen(
              chapterId: chapterId,
              reference: reference,
              targetVerse: widget.initialBibleTargetVerse,
            ),
          ),
        );
      });
    });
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
                  _persistCurrentIndex();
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
    const brandBlue = Color(0xFF06275C);
    const lightBlue = Color(0xFF4F8CE8);
    final playerColor = isDark ? const Color(0xFF07111F) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF24466E).withValues(alpha: 0.72)
        : const Color(0xFFD8E6FF);
    final progressColor = isDark ? lightBlue : brandBlue;
    final controlColor = isDark ? const Color(0xFF0C3D86) : brandBlue;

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
                      : const Color(0xFFE8EEF8),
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
                          gradient: const LinearGradient(
                            colors: [Color(0xFF082A5C), Color(0xFF1552A6)],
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
                                color: isDark ? Colors.white : brandBlue,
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
