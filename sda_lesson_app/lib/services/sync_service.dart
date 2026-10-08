import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../Database/db_helper.dart';
import '../models/quarterly.dart';
import '../providers/app_refresh_providers.dart';

class SyncService {
  static const String _downloadBoxName = 'devotionals_cache';
  static const String _readingStreakBoxName = 'reading_streaks';
  static const String _achievementsBoxName = 'streak_achievements';
  static const List<String> _readingStreakKeys = [
    'read_dates',
    'read_entries',
    'last_read_at',
    'last_read_source',
  ];
  static const List<String> _downloadManifestPrefixes = [
    'egw_download_manifest_',
    'download_manifest_',
  ];
  static const List<String> _highlightPreferencePrefixes = [
    'highlights_',
    'lesson_text_highlights_',
    'bible_highlights_',
  ];
  static const List<String> _readingProgressPreferencePrefixes = [
    'last_read_chapter_',
    'last_read_scroll_',
    'last_read_at_',
    'last_read_day_',
    'last_read_month_',
    'last_read_bible_chapter_',
    'last_read_bible_scroll_',
    'last_read_bible_at_',
  ];
  static const List<String> _bibleNotesPreferencePrefixes = ['bible_notes_'];
  static const List<String> _lessonNotesPreferencePrefixes = ['lesson_notes_'];
  static const List<String> _hymnPreferencePrefixes = ['hymn_favorites_'];
  static const int _downloadRegistrySchemaVersion = 1;
  static const int _preferenceSyncSchemaVersion = 1;
  static const int _readingStreakSyncSchemaVersion = 1;
  static const int _achievementsSyncSchemaVersion = 1;
  static const Duration _cloudOperationTimeout = Duration(seconds: 8);
  static const String _lastRestoreAtKey = 'sync_last_restore_at';
  static const Duration _restoreThrottle = Duration(hours: 1);

  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instance;

  static Timer? _autoSyncTimer;
  static StreamSubscription<int>? _activitySub;
  static bool _hasPendingChanges = false;

  /// Starts event-driven auto sync: any reading activity, highlight, streak,
  /// favourite, note, or download change schedules a debounced cloud push.
  /// Call once at app start.
  static void startAutoSync() {
    _activitySub ??= ReadingActivityBus.stream.skip(1).listen((_) {
      scheduleAutoSync();
    });
  }

  /// Schedules a debounced push of all syncable data. Safe to call on every
  /// local change — only one push is ever pending at a time, and it is
  /// skipped entirely when nothing changed or the user is signed out.
  static void scheduleAutoSync({
    Duration delay = const Duration(seconds: 20),
  }) {
    if (_auth.currentUser == null) return;
    _hasPendingChanges = true;
    if (_autoSyncTimer?.isActive ?? false) return;
    _autoSyncTimer = Timer(delay, () async {
      if (!_hasPendingChanges) return;
      _hasPendingChanges = false;
      await syncNow();
    });
  }

  static Future<void> syncToLocal(
    List<Quarterly> remoteList, {
    String language = 'en',
  }) async {
    final db = DBHelper();
    for (var quarterly in remoteList) {
      // 1. Save metadata to SQLite
      await db.insertQuarterly(quarterly, language: language);

      // 2. Pre-cache the image (downloads it to local storage)
      // This ensures the image is available offline
      await DefaultCacheManager().downloadFile(quarterly.fullCoverUrl);
    }
  }

  static Future<void> restoreOnLogin({bool force = false}) async {
    final user = _auth.currentUser;
    if (user == null) return;

    // Throttle pulls: a full restore on every app resume is heavy. Local
    // changes are already covered by event-driven pushes, and the lifecycle
    // pause handler pushes everything as a safety net.
    final prefs = await SharedPreferences.getInstance();
    final lastRestoreMillis = prefs.getInt(_lastRestoreAtKey);
    final lastRestoreAt = lastRestoreMillis == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastRestoreMillis);
    final now = DateTime.now();
    if (!force &&
        lastRestoreAt != null &&
        now.difference(lastRestoreAt) < _restoreThrottle) {
      return;
    }
    await prefs.setInt(_lastRestoreAtKey, now.millisecondsSinceEpoch);

    await Future.wait([
      _runCloudTask('Download registry restore', () => _restoreDownloadRegistry(user.uid)),
      _runCloudTask('Highlights restore', () => _restoreHighlights(user.uid)),
      _runCloudTask('Reading progress restore', () => _restoreReadingProgress(user.uid)),
      _runCloudTask('Reading streak restore', () => _restoreReadingStreaks(user.uid)),
      _runCloudTask('Achievements restore', () => _restoreAchievements(user.uid)),
      _runCloudTask('Bible notes restore', () => _restoreBibleNotes(user.uid)),
      _runCloudTask('Lesson notes restore', () => _restoreLessonNotes(user.uid)),
      _runCloudTask('Hymn favourites restore', () => _restoreHymnFavorites(user.uid)),
    ]);

    await syncNow();
  }

  static Future<void> flushBeforeLogout() async {
    final user = _auth.currentUser;
    if (user == null) return;

    await Future.wait([
      _runCloudTask('Download registry push', () => _pushDownloadRegistry(user.uid)),
      _runCloudTask('Highlights push', () => _pushHighlights(user.uid)),
      _runCloudTask('Reading progress push', () => _pushReadingProgress(user.uid)),
      _runCloudTask('Reading streak push', () => _pushReadingStreaks(user.uid)),
      _runCloudTask('Achievements push', () => _pushAchievements(user.uid)),
      _runCloudTask('Bible notes push', () => _pushBibleNotes(user.uid)),
      _runCloudTask('Lesson notes push', () => _pushLessonNotes(user.uid)),
      _runCloudTask('Hymn favourites push', () => _pushHymnFavorites(user.uid)),
    ]);
  }

  static Future<bool> syncNow() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    _hasPendingChanges = false;

    await Future.wait([
      _runCloudTask('Download registry push', () => _pushDownloadRegistry(user.uid)),
      _runCloudTask('Highlights push', () => _pushHighlights(user.uid)),
      _runCloudTask('Reading progress push', () => _pushReadingProgress(user.uid)),
      _runCloudTask('Reading streak push', () => _pushReadingStreaks(user.uid)),
      _runCloudTask('Achievements push', () => _pushAchievements(user.uid)),
      _runCloudTask('Bible notes push', () => _pushBibleNotes(user.uid)),
      _runCloudTask('Lesson notes push', () => _pushLessonNotes(user.uid)),
      _runCloudTask('Hymn favourites push', () => _pushHymnFavorites(user.uid)),
    ]);
    return true;
  }

  static Future<void> _runCloudTask(
    String label,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[SyncService] $label failed: $e');
    }
  }

  static Future<void> syncHighlightsNow() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _pushHighlights(user.uid);
  }

  static Future<void> syncReadingStreakNow() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _pushReadingStreaks(user.uid);
  }

  static Future<void> syncAchievementsNow() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _pushAchievements(user.uid);
  }

  static Future<void> _pushDownloadRegistry(String uid) async {
    try {
      final box = await Hive.openBox(_downloadBoxName);
      final items = <Map<String, dynamic>>[];

      for (final key in box.keys) {
        final keyString = key.toString();
        if (!_downloadManifestPrefixes.any(
          (prefix) => keyString.startsWith(prefix),
        )) {
          continue;
        }

        final raw = box.get(key);
        if (raw is! Map) continue;

        final manifest = Map<String, dynamic>.from(raw);
        if (manifest['stopped'] == true) continue;
        if (manifest['isComplete'] != true &&
            manifest['cloudIsComplete'] != true) {
          continue;
        }

        items.add({'key': keyString, 'manifest': _jsonSafeMap(manifest)});
      }

      if (items.isEmpty) return;

      final payload = {
        'schemaVersion': _downloadRegistrySchemaVersion,
        'updatedAt': DateTime.now().toIso8601String(),
        'items': items,
      };

      await _storage
          .ref('users/$uid/downloads/registry.json')
          .putData(
            Uint8List.fromList(utf8.encode(jsonEncode(payload))),
            SettableMetadata(contentType: 'application/json'),
          )
          .timeout(_cloudOperationTimeout);
    } catch (e) {
      debugPrint('[SyncService] Download registry push failed: $e');
    }
  }

  static Future<void> _restoreDownloadRegistry(String uid) async {
    try {
      final bytes = await _storage
          .ref('users/$uid/downloads/registry.json')
          .getData(1024 * 1024)
          .timeout(_cloudOperationTimeout);
      if (bytes == null || bytes.isEmpty) return;

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return;

      final rawItems = decoded['items'];
      if (rawItems is! List) return;

      final box = await Hive.openBox(_downloadBoxName);

      for (final item in rawItems) {
        if (item is! Map) continue;
        final key = item['key']?.toString() ?? '';
        if (key.isEmpty) continue;
        if (!_downloadManifestPrefixes.any(
          (prefix) => key.startsWith(prefix),
        )) {
          continue;
        }

        final rawManifest = item['manifest'];
        if (rawManifest is! Map) continue;

        final localRaw = box.get(key);
        if (localRaw is Map) {
          final local = Map<String, dynamic>.from(localRaw);
          if (local['isComplete'] == true && local['needsRedownload'] != true) {
            continue;
          }
        }

        final manifest = Map<String, dynamic>.from(rawManifest);
        manifest['cloudIsComplete'] = manifest['isComplete'] == true;
        manifest['needsRedownload'] = true;
        manifest['restoredFromCloudAt'] = DateTime.now().toIso8601String();

        await box.put(key, manifest);
      }
    } catch (e) {
      // New accounts will not have a registry yet. That is a normal state.
      debugPrint('[SyncService] Download registry restore skipped: $e');
    }
  }

  static Future<void> _pushHighlights(String uid) async {
    await _pushPreferenceSnapshot(
      uid: uid,
      storagePath: 'users/$uid/highlights/data.json',
      prefixes: _highlightPreferencePrefixes,
      label: 'Highlight',
    );
  }

  static Future<void> _restoreHighlights(String uid) async {
    final didRestore = await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/highlights/data.json',
      prefixes: _highlightPreferencePrefixes,
      label: 'Highlight',
    );

    if (didRestore) {
      ReadingActivityBus.notifyChanged();
    }
  }

  static Future<void> _pushReadingProgress(String uid) async {
    await _pushPreferenceSnapshot(
      uid: uid,
      storagePath: 'users/$uid/progress/data.json',
      prefixes: _readingProgressPreferencePrefixes,
      label: 'Progress',
    );
  }

  static Future<void> _restoreReadingProgress(String uid) async {
    final didRestore = await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/progress/data.json',
      prefixes: _readingProgressPreferencePrefixes,
      label: 'Progress',
    );

    if (didRestore) {
      ReadingActivityBus.notifyChanged();
    }
  }

  static Future<void> _pushReadingStreaks(String uid) async {
    try {
      final box = await Hive.openBox(_readingStreakBoxName);
      final data = <String, dynamic>{};

      for (final key in _readingStreakKeys) {
        final value = box.get(key);
        if (value == null) continue;
        data[key] = _jsonSafe(value);
      }

      if (data.isEmpty) return;

      final payload = {
        'schemaVersion': _readingStreakSyncSchemaVersion,
        'uid': uid,
        'updatedAt': DateTime.now().toIso8601String(),
        'data': data,
      };

      await _storage
          .ref('users/$uid/reading_streaks/data.json')
          .putData(
            Uint8List.fromList(utf8.encode(jsonEncode(payload))),
            SettableMetadata(contentType: 'application/json'),
          )
          .timeout(_cloudOperationTimeout);
    } catch (e) {
      debugPrint('[SyncService] Reading streak push failed: $e');
    }
  }

  static Future<void> _restoreReadingStreaks(String uid) async {
    try {
      final bytes = await _storage
          .ref('users/$uid/reading_streaks/data.json')
          .getData(5 * 1024 * 1024)
          .timeout(_cloudOperationTimeout);
      if (bytes == null || bytes.isEmpty) return;

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return;

      final rawData = decoded['data'];
      if (rawData is! Map) return;

      final box = await Hive.openBox(_readingStreakBoxName);
      var restoredAny = false;

      for (final entry in rawData.entries) {
        final key = entry.key.toString();
        if (!_readingStreakKeys.contains(key)) continue;
        final value = entry.value;

        if (key == 'read_dates' && value is List) {
          final local =
              (box.get(key) as List?)?.map((e) => e.toString()) ??
              const Iterable<String>.empty();
          final remote = value.map((e) => e.toString());
          final merged = _mergeStringLists(local.toList(), remote.toList())
            ..sort();
          await box.put(key, merged);
          restoredAny = true;
        } else if (key == 'read_entries' && value is List) {
          final local = box.get(key);
          final merged = _mergeReadingStreakEntries(local, value);
          await box.put(key, merged);
          restoredAny = true;
        } else if (key == 'last_read_at') {
          final merged = _latestIsoDateString(box.get(key), value);
          if (merged != null) {
            await box.put(key, merged);
            restoredAny = true;
          }
        } else if (key == 'last_read_source' && value != null) {
          await box.put(key, value.toString());
          restoredAny = true;
        }
      }

      if (restoredAny) {
        ReadingActivityBus.notifyChanged();
      }
    } catch (e) {
      debugPrint('[SyncService] Reading streak restore skipped: $e');
    }
  }

  static Future<void> _pushAchievements(String uid) async {
    try {
      final box = await Hive.openBox(_achievementsBoxName);
      final data = box.toMap().map((k, v) => MapEntry(k.toString(), v));
      if (data.isEmpty) return;

      final payload = {
        'schemaVersion': _achievementsSyncSchemaVersion,
        'uid': uid,
        'updatedAt': DateTime.now().toIso8601String(),
        'data': data,
      };

      await _storage
          .ref('users/$uid/achievements/data.json')
          .putData(
            Uint8List.fromList(utf8.encode(jsonEncode(payload))),
            SettableMetadata(contentType: 'application/json'),
          )
          .timeout(_cloudOperationTimeout);
    } catch (e) {
      debugPrint('[SyncService] Achievements push failed: $e');
    }
  }

  static Future<void> _restoreAchievements(String uid) async {
    try {
      final bytes = await _storage
          .ref('users/$uid/achievements/data.json')
          .getData(1024 * 1024)
          .timeout(_cloudOperationTimeout);
      if (bytes == null || bytes.isEmpty) return;

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return;

      final rawData = decoded['data'];
      if (rawData is! Map) return;

      final box = await Hive.openBox(_achievementsBoxName);
      var restoredAny = false;

      for (final entry in rawData.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        final local = box.get(key);
        if (local != null) continue; // don't overwrite local
        await box.put(key, value);
        restoredAny = true;
      }

      if (restoredAny) {
        ReadingActivityBus.notifyChanged();
      }
    } catch (e) {
      debugPrint('[SyncService] Achievements restore skipped: $e');
    }
  }

  static Future<void> _pushBibleNotes(String uid) async {
    await _pushPreferenceSnapshot(
      uid: uid,
      storagePath: 'users/$uid/bible_notes/data.json',
      prefixes: _bibleNotesPreferencePrefixes,
      label: 'Bible notes',
    );
  }

  static Future<void> _restoreBibleNotes(String uid) async {
    await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/bible_notes/data.json',
      prefixes: _bibleNotesPreferencePrefixes,
      label: 'Bible notes',
    );
  }

  static Future<void> _pushLessonNotes(String uid) async {
    await _pushPreferenceSnapshot(
      uid: uid,
      storagePath: 'users/$uid/lesson_notes/data.json',
      prefixes: _lessonNotesPreferencePrefixes,
      label: 'Lesson notes',
    );
  }

  static Future<void> _restoreLessonNotes(String uid) async {
    await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/lesson_notes/data.json',
      prefixes: _lessonNotesPreferencePrefixes,
      label: 'Lesson notes',
    );
  }

  static Future<void> _pushHymnFavorites(String uid) async {
    await _pushPreferenceSnapshot(
      uid: uid,
      storagePath: 'users/$uid/hymns/favorites.json',
      prefixes: _hymnPreferencePrefixes,
      label: 'Hymn favourites',
    );
  }

  static Future<void> _restoreHymnFavorites(String uid) async {
    await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/hymns/favorites.json',
      prefixes: _hymnPreferencePrefixes,
      label: 'Hymn favourites',
    );
  }

  static Future<void> _pushPreferenceSnapshot({
    required String uid,
    required String storagePath,
    required List<String> prefixes,
    required String label,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = <String, dynamic>{};

      for (final key in prefs.getKeys()) {
        if (!prefixes.any(key.startsWith)) continue;
        final value = prefs.get(key);
        if (value == null) continue;
        data[key] = _jsonSafe(value);
      }

      if (data.isEmpty) return;

      final payload = {
        'schemaVersion': _preferenceSyncSchemaVersion,
        'uid': uid,
        'updatedAt': DateTime.now().toIso8601String(),
        'data': data,
      };

      await _storage
          .ref(storagePath)
          .putData(
            Uint8List.fromList(utf8.encode(jsonEncode(payload))),
            SettableMetadata(contentType: 'application/json'),
          )
          .timeout(_cloudOperationTimeout);
    } catch (e) {
      debugPrint('[SyncService] $label push failed: $e');
    }
  }

  static Future<bool> _restorePreferenceSnapshot({
    required String storagePath,
    required List<String> prefixes,
    required String label,
  }) async {
    try {
      final bytes = await _storage
          .ref(storagePath)
          .getData(5 * 1024 * 1024)
          .timeout(_cloudOperationTimeout);
      if (bytes == null || bytes.isEmpty) return false;

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return false;

      final rawData = decoded['data'];
      if (rawData is! Map) return false;

      final prefs = await SharedPreferences.getInstance();
      var restoredAny = false;

      for (final entry in rawData.entries) {
        final key = entry.key.toString();
        if (!prefixes.any(key.startsWith)) continue;

        final didRestore = await _restorePreferenceValue(
          prefs: prefs,
          key: key,
          value: entry.value,
          mergeWithExisting: _isMergedPreferenceKey(key),
        );
        restoredAny = restoredAny || didRestore;
      }

      if (restoredAny) {
        debugPrint('[SyncService] $label restored successfully.');
      }

      return restoredAny;
    } catch (e) {
      debugPrint('[SyncService] $label restore skipped: $e');
      return false;
    }
  }

  static Future<bool> _restorePreferenceValue({
    required SharedPreferences prefs,
    required String key,
    required dynamic value,
    bool mergeWithExisting = false,
  }) async {
    if (value == null) return false;

    if (mergeWithExisting) {
      return _restoreMergedHighlightValue(prefs: prefs, key: key, value: value);
    }

    if (value is bool) return prefs.setBool(key, value);
    if (value is int) return prefs.setInt(key, value);
    if (value is double) return prefs.setDouble(key, value);
    if (value is num) return prefs.setDouble(key, value.toDouble());
    if (value is String) return prefs.setString(key, value);
    if (value is List) {
      return prefs.setStringList(
        key,
        value.map((item) => item.toString()).toList(),
      );
    }
    if (value is Map) {
      return prefs.setString(key, jsonEncode(_jsonSafeMap(value)));
    }

    return prefs.setString(key, value.toString());
  }

  static bool _isMergedPreferenceKey(String key) {
    return _highlightPreferencePrefixes.any(key.startsWith) ||
        _bibleNotesPreferencePrefixes.any(key.startsWith);
  }

  static Future<bool> _restoreMergedHighlightValue({
    required SharedPreferences prefs,
    required String key,
    required dynamic value,
  }) async {
    if (value is List) {
      final local = prefs.getStringList(key) ?? const <String>[];
      final remote = value.map((item) => item.toString()).toList();
      return prefs.setStringList(key, _mergeStringLists(local, remote));
    }

    if (value is String) {
      final local = prefs.getString(key);
      return prefs.setString(key, _mergeJsonArrayStrings(local, value));
    }

    return _restorePreferenceValue(prefs: prefs, key: key, value: value);
  }

  static String _mergeJsonArrayStrings(String? localValue, String remoteValue) {
    if (localValue == null || localValue.trim().isEmpty) return remoteValue;

    try {
      final localDecoded = jsonDecode(localValue);
      final remoteDecoded = jsonDecode(remoteValue);
      if (localDecoded is! List || remoteDecoded is! List) return remoteValue;

      if ([
        ...localDecoded,
        ...remoteDecoded,
      ].any((item) => item is Map && item['id'] != null)) {
        final byId = <String, dynamic>{};
        final anonymous = <dynamic>[];

        for (final item in [...remoteDecoded, ...localDecoded]) {
          if (item is Map && item['id'] != null) {
            byId[item['id'].toString()] = _jsonSafeMap(item);
          } else {
            anonymous.add(item);
          }
        }

        return jsonEncode([...anonymous, ...byId.values]);
      }

      final seen = <String>{};
      final merged = <dynamic>[];
      for (final item in [...localDecoded, ...remoteDecoded]) {
        final key = jsonEncode(_jsonSafe(item));
        if (seen.add(key)) merged.add(item);
      }
      return jsonEncode(merged);
    } catch (_) {
      return localValue;
    }
  }

  static List<String> _mergeStringLists(
    List<String> localList,
    List<String> remoteList,
  ) {
    final seen = <String>{};
    final merged = <String>[];
    for (final value in [...localList, ...remoteList]) {
      if (seen.add(value)) merged.add(value);
    }
    return merged;
  }

  static List<Map<String, dynamic>> _mergeReadingStreakEntries(
    dynamic localValue,
    List<dynamic> remoteValue,
  ) {
    final byId = <String, Map<String, dynamic>>{};
    final anonymous = <Map<String, dynamic>>[];

    void addEntry(dynamic raw) {
      if (raw is! Map) return;
      final entry = _jsonSafeMap(raw);
      final id = (entry['id'] ?? '').toString().trim();
      if (id.isEmpty) {
        anonymous.add(entry);
        return;
      }

      final existing = byId[id];
      if (existing == null ||
          _entryDateMillis(entry) >= _entryDateMillis(existing)) {
        byId[id] = entry;
      }
    }

    if (localValue is List) {
      for (final item in localValue) {
        addEntry(item);
      }
    }
    for (final item in remoteValue) {
      addEntry(item);
    }

    final entries = [...anonymous, ...byId.values];
    entries.sort((a, b) => _entryDateMillis(a).compareTo(_entryDateMillis(b)));
    return entries;
  }

  static int _entryDateMillis(Map<String, dynamic> entry) {
    final parsed = DateTime.tryParse((entry['lastReadAt'] ?? '').toString());
    return parsed?.millisecondsSinceEpoch ?? 0;
  }

  static String? _latestIsoDateString(dynamic localValue, dynamic remoteValue) {
    final local = DateTime.tryParse(localValue?.toString() ?? '');
    final remote = DateTime.tryParse(remoteValue?.toString() ?? '');

    if (local == null) return remote?.toIso8601String();
    if (remote == null) return local.toIso8601String();
    return remote.isAfter(local)
        ? remote.toIso8601String()
        : local.toIso8601String();
  }

  static Map<String, dynamic> _jsonSafeMap(Map<dynamic, dynamic> source) {
    return source.map(
      (key, value) => MapEntry(key.toString(), _jsonSafe(value)),
    );
  }

  static dynamic _jsonSafe(dynamic value) {
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is List) return value.map(_jsonSafe).toList();
    if (value is Map) return _jsonSafeMap(value);
    return value.toString();
  }
}
