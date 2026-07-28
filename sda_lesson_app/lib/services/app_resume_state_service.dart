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

  static Future<void> saveMainTab(int index) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(mainTabKey, index.clamp(0, 4).toInt());
  }

  static Future<void> saveReader({
    required String lessonIndex,
    required String lessonTitle,
    required double scrollOffset,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt(mainTabKey, 1),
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
    final prefs = await SharedPreferences.getInstance();
    final tabIndex = (prefs.getInt(mainTabKey) ?? 0).clamp(0, 4).toInt();
    return AppResumeState(tabIndex: tabIndex, reader: _readerFromPrefs(prefs));
  }

  static Future<AppResumeReaderState?> loadReader() async {
    final prefs = await SharedPreferences.getInstance();
    return _readerFromPrefs(prefs);
  }

  static Future<void> clearReader() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.remove(readerLessonIndexKey),
      prefs.remove(readerLessonTitleKey),
      prefs.remove(readerScrollOffsetKey),
      prefs.remove(readerSavedAtKey),
    ]);
  }

  static AppResumeReaderState? _readerFromPrefs(SharedPreferences prefs) {
    final lessonIndex = prefs.getString(readerLessonIndexKey)?.trim();
    if (lessonIndex == null || lessonIndex.isEmpty) return null;

    return AppResumeReaderState(
      lessonIndex: lessonIndex,
      lessonTitle:
          prefs.getString(readerLessonTitleKey)?.trim().isNotEmpty == true
          ? prefs.getString(readerLessonTitleKey)!.trim()
          : 'Lesson',
      scrollOffset: prefs.getDouble(readerScrollOffsetKey) ?? 0,
    );
  }
}
