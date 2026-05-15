import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dashboard_screen.dart';
import 'reader_screen.dart';
import 'bible_reader_screen.dart';
import 'study_screen.dart';
import 'library_hub_screen.dart';
import 'downloads_screen.dart';
import 'profile_tab_screen.dart';

class MainNavigation extends StatefulWidget {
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
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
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
        bottomNavigationBar: NavigationBar(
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
