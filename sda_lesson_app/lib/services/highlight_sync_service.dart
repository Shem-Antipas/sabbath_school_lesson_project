import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HighlightSyncService {
  static String _cloudPath(String resourceType, String resourceId) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return '';

    final safeType = Uri.encodeComponent(resourceType);
    final safeId = Uri.encodeComponent(resourceId);
    return 'users/$uid/highlights/$safeType/$safeId.json';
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
}
