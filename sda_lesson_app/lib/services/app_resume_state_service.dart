import 'package:shared_preferences/shared_preferences.dart';

class AppResumeState {
  final int tabIndex;
  final AppResumeReaderState? reader;

  const AppResumeState({required this.tabIndex, this.reader});
}

class AppResumeReaderState {
  final String lessonIndex;
  final String lessonTitle;
  final double scrollOffset;

  const AppResumeReaderState({
    required this.lessonIndex,
    required this.lessonTitle,
    required this.scrollOffset,
  });
}

class AppResumeStateService {
  static const String mainTabKey = 'main_navigation_last_tab_index';
  static const String readerLessonIndexKey = 'app_resume_reader_lesson_index';
  static const String readerLessonTitleKey = 'app_resume_reader_lesson_title';
  static const String readerScrollOffsetKey = 'app_resume_reader_scroll_offset';
  static const String readerSavedAtKey = 'app_resume_reader_saved_at';
  static const String recentAppsClearedKey = 'app_resume_recent_apps_cleared';
  static const Duration readerStateMaxAge = Duration(days: 7);

  static Future<void> saveMainTab(int index) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(recentAppsClearedKey) == true) return;
    await prefs.setInt(mainTabKey, index.clamp(0, 4).toInt());
  }

  static Future<void> saveReader({
    required int tabIndex,
    required String lessonIndex,
    required String lessonTitle,
    required double scrollOffset,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(recentAppsClearedKey) == true) return;
    await Future.wait([
      prefs.setInt(mainTabKey, tabIndex.clamp(0, 4).toInt()),
      prefs.setString(readerLessonIndexKey, lessonIndex),
      prefs.setString(readerLessonTitleKey, lessonTitle),
      prefs.setDouble(
        readerScrollOffsetKey,
        scrollOffset < 0 ? 0 : scrollOffset,
      ),
      prefs.setInt(readerSavedAtKey, DateTime.now().millisecondsSinceEpoch),
    ]);
  }

  static Future<AppResumeState> load() async {
    return loadForLaunch();
  }

  static Future<AppResumeState> loadForLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(recentAppsClearedKey) == true) {
      await _clearAll(prefs);
      return const AppResumeState(tabIndex: 0);
    }

    final tabIndex = (prefs.getInt(mainTabKey) ?? 0).clamp(0, 4).toInt();
    return AppResumeState(tabIndex: tabIndex, reader: _readerFromPrefs(prefs));
  }

  static Future<AppResumeReaderState?> loadReader() async {
    final prefs = await SharedPreferences.getInstance();
    return _readerFromPrefs(prefs);
  }

  static Future<void> clearReader() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearReaderKeys(prefs);
  }

  static Future<void> markRecentAppsCleared() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(recentAppsClearedKey, true);
  }

  static Future<void> clearRecentAppsCleared() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(recentAppsClearedKey);
  }

  static AppResumeReaderState? _readerFromPrefs(SharedPreferences prefs) {
    final lessonIndex = prefs.getString(readerLessonIndexKey)?.trim();
    if (lessonIndex == null || lessonIndex.isEmpty) return null;

    final savedAt = prefs.getInt(readerSavedAtKey);
    if (savedAt != null) {
      final age = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(savedAt),
      );
      if (age > readerStateMaxAge) return null;
    }

    final rawTitle = prefs.getString(readerLessonTitleKey)?.trim();
    final lessonTitle = rawTitle != null && rawTitle.isNotEmpty
        ? rawTitle
        : 'Lesson';

    return AppResumeReaderState(
      lessonIndex: lessonIndex,
      lessonTitle: lessonTitle,
      scrollOffset: prefs.getDouble(readerScrollOffsetKey) ?? 0,
    );
  }

  static Future<void> _clearReaderKeys(SharedPreferences prefs) async {
    await Future.wait([
      prefs.remove(readerLessonIndexKey),
      prefs.remove(readerLessonTitleKey),
      prefs.remove(readerScrollOffsetKey),
      prefs.remove(readerSavedAtKey),
    ]);
  }

  static Future<void> _clearAll(SharedPreferences prefs) async {
    await Future.wait([
      prefs.setInt(mainTabKey, 0),
      prefs.remove(recentAppsClearedKey),
      prefs.remove(readerLessonIndexKey),
      prefs.remove(readerLessonTitleKey),
      prefs.remove(readerScrollOffsetKey),
      prefs.remove(readerSavedAtKey),
    ]);
  }
}
