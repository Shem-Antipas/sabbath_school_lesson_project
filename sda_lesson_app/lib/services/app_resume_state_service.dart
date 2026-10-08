import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class AppResumeState {
  final int tabIndex;
  final AppResumeReaderState? reader;
  final AppResumeResource? resource;

  /// How long ago the app was backgrounded before this launch, when known.
  /// Non-null only when the process was killed while in the background (the
  /// paused marker was never cleared by a warm resume). Used to skip the
  /// branding delay so a background-kill restart feels instant.
  final Duration? pausedAgo;

  const AppResumeState({
    required this.tabIndex,
    this.reader,
    this.resource,
    this.pausedAgo,
  });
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
  static const String tabIndexKey = 'app_resume_tab_index';
  static const String tabSavedAtKey = 'app_resume_tab_saved_at';
  static const String resourceKey = 'app_resume_resource';
  static const String readerLessonIndexKey = 'app_resume_reader_lesson_index';
  static const String readerLessonTitleKey = 'app_resume_reader_lesson_title';
  static const String readerScrollOffsetKey = 'app_resume_reader_scroll_offset';
  static const String readerSavedAtKey = 'app_resume_reader_saved_at';
  static const String pausedAtKey = 'app_resume_paused_at';
  static const int maxTabIndex = 4;
  static const Duration tabStateMaxAge = Duration(days: 30);
  static const Duration readerStateMaxAge = Duration(days: 7);
  static const Duration resourceStateMaxAge = Duration(days: 30);

  /// Background kills within this window are treated as the same session:
  /// the splash screen skips its branding delay for them.
  static const Duration quickResumeWindow = Duration(minutes: 30);

  static Future<AppResumeState> loadForLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    Duration? pausedAgo;
    final pausedAt = prefs.getInt(pausedAtKey);
    if (pausedAt != null) {
      await prefs.remove(pausedAtKey);
      pausedAgo = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(pausedAt),
      );
    }
    final tabIndex = _tabIndexFromPrefs(prefs);
    // The stopping point follows where the user actually was: a saved
    // resource is only honoured while its tab is still the active one.
    // Once the user leaves the reader for a menu (tab switch) the menu
    // becomes the stopping point and the stale resource is discarded.
    final savedResource = _resourceFromPrefs(prefs);
    AppResumeResource? resource;
    if (savedResource != null) {
      if (savedResource.tabIndex == tabIndex) {
        resource = savedResource;
      } else {
        await prefs.remove(resourceKey);
      }
    }
    return AppResumeState(
      tabIndex: tabIndex,
      reader: resource == null && tabIndex == 1
          ? _readerFromPrefs(prefs)
          : null,
      resource: resource,
      pausedAgo: pausedAgo,
    );
  }

  static Future<void> saveTabIndex(int tabIndex) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt(tabIndexKey, tabIndex.clamp(0, maxTabIndex).toInt()),
      prefs.setInt(tabSavedAtKey, DateTime.now().millisecondsSinceEpoch),
    ]);
  }

  /// In-memory session tracking so that when reader screens are stacked
  /// (e.g. a devotional opens an EGW book), only the most recently opened
  /// reader is allowed to clear the saved resource when it is closed.
  static int _resumeSessionCounter = 0;
  static int _activeResumeSession = 0;

  /// Claim a session id for a reader screen. Ids increase monotonically,
  /// so a larger id belongs to a more recently opened reader.
  static int claimResumeSession() => ++_resumeSessionCounter;

  static Future<void> saveResource(
    AppResumeResource resource, {
    int? session,
  }) async {
    if (session != null) {
      _activeResumeSession = session;
    }
    final prefs = await SharedPreferences.getInstance();
    final normalized = resource.copyWith(
      tabIndex: resource.tabIndex.clamp(0, maxTabIndex).toInt(),
      savedAt: DateTime.now(),
    );
    await Future.wait([
      prefs.setString(resourceKey, jsonEncode(normalized.toJson())),
      prefs.setInt(tabIndexKey, normalized.tabIndex),
      prefs.setInt(tabSavedAtKey, normalized.savedAt.millisecondsSinceEpoch),
    ]);
  }

  static Future<void> clearResource() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(resourceKey);
  }

  /// Clears the saved resume resource, but only when it still belongs to the
  /// caller: [type] must match, and when [idKey]/[idValue] are provided the
  /// payload value must match too. When [session] is provided, a newer reader
  /// that has since saved its own state blocks the clear, which prevents a
  /// stale screen in the navigation stack from wiping a newer screen's state.
  static Future<void> clearResourceIfMatches({
    required String type,
    String? idKey,
    String? idValue,
    int? session,
  }) async {
    if (session != null && session != _activeResumeSession) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(resourceKey);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['type']?.toString() != type) return;
      if (idKey != null && idValue != null) {
        final rawPayload = decoded['payload'];
        if (rawPayload is! Map) return;
        if (rawPayload[idKey]?.toString() != idValue) return;
      }
      await prefs.remove(resourceKey);
    } catch (_) {
      // Ignore malformed stored state.
    }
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

  static int _tabIndexFromPrefs(SharedPreferences prefs) {
    final savedAt = prefs.getInt(tabSavedAtKey);
    if (savedAt != null) {
      final age = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(savedAt),
      );
      if (age > tabStateMaxAge) return 0;
    }

    return (prefs.getInt(tabIndexKey) ?? 0).clamp(0, maxTabIndex).toInt();
  }

  static AppResumeResource? _resourceFromPrefs(SharedPreferences prefs) {
    final raw = prefs.getString(resourceKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final resource = AppResumeResource.fromJson(decoded);
      final age = DateTime.now().difference(resource.savedAt);
      if (age > resourceStateMaxAge) return null;
      if (resource.type.trim().isEmpty) return null;
      return resource;
    } catch (_) {
      return null;
    }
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

class AppResumeResource {
  final String type;
  final int tabIndex;
  final Map<String, dynamic> payload;
  final DateTime savedAt;

  const AppResumeResource({
    required this.type,
    required this.tabIndex,
    required this.payload,
    required this.savedAt,
  });

  AppResumeResource copyWith({
    String? type,
    int? tabIndex,
    Map<String, dynamic>? payload,
    DateTime? savedAt,
  }) {
    return AppResumeResource(
      type: type ?? this.type,
      tabIndex: tabIndex ?? this.tabIndex,
      payload: payload ?? this.payload,
      savedAt: savedAt ?? this.savedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'type': type,
      'tabIndex': tabIndex,
      'payload': payload,
      'savedAt': savedAt.millisecondsSinceEpoch,
    };
  }

  factory AppResumeResource.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return AppResumeResource(
      type: json['type']?.toString() ?? '',
      tabIndex: json['tabIndex'] is int ? json['tabIndex'] as int : 0,
      payload: rawPayload is Map
          ? rawPayload.map((key, value) => MapEntry(key.toString(), value))
          : const <String, dynamic>{},
      savedAt: DateTime.fromMillisecondsSinceEpoch(
        json['savedAt'] is int ? json['savedAt'] as int : 0,
      ),
    );
  }
}
