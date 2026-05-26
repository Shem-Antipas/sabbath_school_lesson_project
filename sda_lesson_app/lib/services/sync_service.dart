import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/db_helper.dart';
import '../models/quarterly.dart';
import '../providers/app_refresh_providers.dart';

class SyncService {
  static const String _downloadBoxName = 'devotionals_cache';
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
  ];
  static const int _downloadRegistrySchemaVersion = 1;
  static const int _preferenceSyncSchemaVersion = 1;

  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final FirebaseStorage _storage = FirebaseStorage.instance;

  static Future<void> syncToLocal(List<Quarterly> remoteList) async {
    final db = DBHelper();
    for (var quarterly in remoteList) {
      // 1. Save metadata to SQLite
      await db.insertQuarterly(quarterly);

      // 2. Pre-cache the image (downloads it to local storage)
      // This ensures the image is available offline
      await DefaultCacheManager().downloadFile(quarterly.fullCoverUrl);
    }
  }

  static Future<void> restoreOnLogin() async {
    final user = _auth.currentUser;
    if (user == null) return;

    await Future.wait([
      _restoreDownloadRegistry(user.uid),
      _restoreHighlights(user.uid),
      _restoreReadingProgress(user.uid),
    ]);
  }

  static Future<void> flushBeforeLogout() async {
    final user = _auth.currentUser;
    if (user == null) return;

    await Future.wait([
      _pushDownloadRegistry(user.uid),
      _pushHighlights(user.uid),
      _pushReadingProgress(user.uid),
    ]);
  }

  static Future<void> syncNow() async {
    final user = _auth.currentUser;
    if (user == null) return;

    await Future.wait([
      _pushDownloadRegistry(user.uid),
      _pushHighlights(user.uid),
      _pushReadingProgress(user.uid),
    ]);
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
          );
    } catch (e) {
      debugPrint('[SyncService] Download registry push failed: $e');
    }
  }

  static Future<void> _restoreDownloadRegistry(String uid) async {
    try {
      final bytes = await _storage
          .ref('users/$uid/downloads/registry.json')
          .getData(1024 * 1024);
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
    await _restorePreferenceSnapshot(
      storagePath: 'users/$uid/highlights/data.json',
      prefixes: _highlightPreferencePrefixes,
      label: 'Highlight',
    );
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
          );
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
      final bytes = await _storage.ref(storagePath).getData(5 * 1024 * 1024);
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
        );
        restoredAny = restoredAny || didRestore;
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
  }) async {
    if (value == null) return false;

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
