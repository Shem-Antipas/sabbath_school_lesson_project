import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_refresh_providers.dart';
import 'sync_service.dart';

class HighlightSyncService {
  static Future<void> _refreshLocalJsonFromCloud({
    required SharedPreferences prefs,
    required String path,
    String? localKey,
  }) async {
    if (localKey == null) return;
    try {
      final data = await FirebaseStorage.instance
          .ref(path)
          .getData(1024 * 1024);
      if (data == null || data.isEmpty) return;
      final cloudValue = utf8.decode(data);
      if (cloudValue.trim().isEmpty) return;
      final localValue = prefs.getString(localKey);
      final merged = _mergeJsonArrayStrings(localValue, cloudValue);
      if (merged != localValue) {
        await prefs.setString(localKey, merged);
        ReadingActivityBus.notifyChanged();
      }
    } catch (_) {
      // Best-effort background refresh only.
    }
  }

  static Future<void> _refreshLocalListFromCloud({
    required SharedPreferences prefs,
    required String path,
    String? localKey,
  }) async {
    if (localKey == null) return;
    try {
      final data = await FirebaseStorage.instance
          .ref(path)
          .getData(1024 * 1024);
      if (data == null || data.isEmpty) return;
      final decoded = json.decode(utf8.decode(data));
      if (decoded is! List) return;
      final cloudList = decoded.map((e) => e.toString()).toList();
      if (cloudList.isEmpty) return;
      final localList = prefs.getStringList(localKey) ?? const <String>[];
      final merged = _mergeStringLists(localList, cloudList);
      if (jsonEncode(localList) != jsonEncode(merged)) {
        await prefs.setStringList(localKey, merged);
        ReadingActivityBus.notifyChanged();
      }
    } catch (_) {
      // Best-effort background refresh only.
    }
  }

  static String _cloudPath(String resourceType, String resourceId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return '';

    final safeType = Uri.encodeComponent(resourceType);
    final safeId = Uri.encodeComponent(resourceId);
    return 'users/$uid/highlights/$safeType/$safeId.json';
  }

  static String _cloudDirectory(String resourceType) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return '';

    final safeType = Uri.encodeComponent(resourceType);
    return 'users/$uid/highlights/$safeType';
  }

  static Future<List<String>> listCloudResourceIds(String resourceType) async {
    final path = _cloudDirectory(resourceType);
    if (path.isEmpty) return <String>[];

    try {
      final result = await FirebaseStorage.instance.ref(path).listAll();
      return result.items
          .map((item) {
            final name = item.name;
            final withoutJson = name.endsWith('.json')
                ? name.substring(0, name.length - 5)
                : name;
            return Uri.decodeComponent(withoutJson);
          })
          .where((id) => id.trim().isNotEmpty)
          .toSet()
          .toList();
    } catch (_) {
      return <String>[];
    }
  }

  static Future<String?> loadJson({
    required String resourceType,
    required String resourceId,
    String? localKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final localValue = localKey == null ? null : prefs.getString(localKey);

    final path = _cloudPath(resourceType, resourceId);
    if (path.isEmpty) return localValue;

    if (localValue != null && localValue.trim().isNotEmpty) {
      _refreshLocalJsonFromCloud(prefs: prefs, path: path, localKey: localKey);
      return localValue;
    }

    try {
      final data = await FirebaseStorage.instance
          .ref(path)
          .getData(1024 * 1024);
      if (data == null || data.isEmpty) return localValue;

      final cloudValue = utf8.decode(data);
      if (localKey != null && cloudValue.trim().isNotEmpty) {
        await prefs.setString(localKey, cloudValue);
      }
      return cloudValue;
    } catch (_) {
      return localValue;
    }
  }

  static Future<List<String>> loadStringList({
    required String resourceType,
    required String resourceId,
    String? localKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final localList = localKey == null
        ? <String>[]
        : prefs.getStringList(localKey) ?? <String>[];

    final path = _cloudPath(resourceType, resourceId);
    if (path.isEmpty) return localList;

    if (localList.isNotEmpty) {
      _refreshLocalListFromCloud(prefs: prefs, path: path, localKey: localKey);
      return localList;
    }

    try {
      final data = await FirebaseStorage.instance
          .ref(path)
          .getData(1024 * 1024);
      if (data == null || data.isEmpty) return localList;

      final decoded = json.decode(utf8.decode(data));
      final cloudList = decoded is List
          ? decoded.map((e) => e.toString()).toList()
          : <String>[];
      if (cloudList.isNotEmpty && localKey != null) {
        await prefs.setStringList(localKey, cloudList);
      }
      return cloudList.isNotEmpty ? cloudList : localList;
    } catch (_) {
      return localList;
    }
  }

  static Future<void> saveJson({
    required String resourceType,
    required String resourceId,
    required String jsonString,
    String? localKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (localKey != null) {
      await prefs.setString(localKey, jsonString);
    }
    unawaited(SyncService.syncHighlightsNow());

    final path = _cloudPath(resourceType, resourceId);
    if (path.isEmpty) return;

    try {
      await FirebaseStorage.instance
          .ref(path)
          .putData(
            utf8.encode(jsonString),
            SettableMetadata(contentType: 'application/json'),
          );
    } catch (_) {
      // Local cache remains valid even when cloud sync is unavailable.
    }
  }

  static Future<void> saveStringList({
    required String resourceType,
    required String resourceId,
    required List<String> values,
    String? localKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (localKey != null) {
      await prefs.setStringList(localKey, values);
    }
    unawaited(SyncService.syncHighlightsNow());

    final path = _cloudPath(resourceType, resourceId);
    if (path.isEmpty) return;

    try {
      await FirebaseStorage.instance
          .ref(path)
          .putData(
            utf8.encode(json.encode(values)),
            SettableMetadata(contentType: 'application/json'),
          );
    } catch (_) {
      // Local cache remains valid even when cloud sync is unavailable.
    }
  }

  static String _mergeJsonArrayStrings(String? localValue, String cloudValue) {
    if (localValue == null || localValue.trim().isEmpty) return cloudValue;

    try {
      final localDecoded = jsonDecode(localValue);
      final cloudDecoded = jsonDecode(cloudValue);
      if (localDecoded is! List || cloudDecoded is! List) return cloudValue;

      final seen = <String>{};
      final merged = <dynamic>[];
      for (final item in [...localDecoded, ...cloudDecoded]) {
        final key = jsonEncode(item);
        if (seen.add(key)) merged.add(item);
      }
      return jsonEncode(merged);
    } catch (_) {
      return localValue;
    }
  }

  static List<String> _mergeStringLists(
    List<String> localList,
    List<String> cloudList,
  ) {
    final seen = <String>{};
    final merged = <String>[];
    for (final value in [...localList, ...cloudList]) {
      if (seen.add(value)) merged.add(value);
    }
    return merged;
  }
}
