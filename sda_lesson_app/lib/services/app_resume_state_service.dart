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
  static const String readerLessonIndexKey = 'app_resume_reader_lesson_index';
  static const String readerLessonTitleKey = 'app_resume_reader_lesson_title';
  static const String readerScrollOffsetKey = 'app_resume_reader_scroll_offset';
  static const String readerSavedAtKey = 'app_resume_reader_saved_at';
  static const String pausedAtKey = 'app_resume_paused_at';
  static const Duration readerStateMaxAge = Duration(days: 7);

  static Future<AppResumeState> loadForLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    final wasKilled = prefs.containsKey(pausedAtKey);
    if (wasKilled) {
      await _clearReaderKeys(prefs);
      await prefs.remove(pausedAtKey);
    }
    return AppResumeState(tabIndex: 0);
  }

  static Future<AppResumeReaderState?> loadReader() async {
    final prefs = await SharedPreferences.getInstance();
    return _readerFromPrefs(prefs);
  }

  static Future<void> saveReader({
    required String lessonIndex,
    required String lessonTitle,
    required double scrollOffset,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setString(readerLessonIndexKey, lessonIndex),
      prefs.setString(readerLessonTitleKey, lessonTitle),
      prefs.setDouble(
        readerScrollOffsetKey,
        scrollOffset < 0 ? 0 : scrollOffset,
      ),
      prefs.setInt(readerSavedAtKey, DateTime.now().millisecondsSinceEpoch),
    ]);
  }

  static Future<void> clearReader() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearReaderKeys(prefs);
  }

  /// Call from [didChangeAppLifecycleState.paused].
  static Future<void> markPaused() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(pausedAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// Call from [didChangeAppLifecycleState.resumed] or [detached].
  static Future<void> clearPausedFlag() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(pausedAtKey);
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
}
