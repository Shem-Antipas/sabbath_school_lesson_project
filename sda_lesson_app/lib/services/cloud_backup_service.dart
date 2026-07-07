import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CloudBackupService {
  static const String _lastBackupKey = 'last_backup_timestamp';
  static const String _lastRestoreKey = 'last_restore_timestamp';

  static const String _streakCollection = 'user_backups';
  static const String _prefsDocument = 'preferences';

  static Future<DateTime?> getLastBackupTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_lastBackupKey);
    return ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  static Future<void> setLastBackupTime(DateTime t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastBackupKey, t.millisecondsSinceEpoch);
  }

  static Future<void> setLastRestoreTime(DateTime t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastRestoreKey, t.millisecondsSinceEpoch);
  }

  static Future<DateTime?> getLastRestoreTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ts = prefs.getInt(_lastRestoreKey);
    return ts != null ? DateTime.fromMillisecondsSinceEpoch(ts) : null;
  }

  static String? _uid() => FirebaseAuth.instance.currentUser?.uid;

  static Future<bool> backup() async {
    final uid = _uid();
    if (uid == null) return false;

    try {
      final streakBox = await Hive.openBox('reading_streak');
      final prefs = await SharedPreferences.getInstance();

      final data = {
        'streak': streakBox.toMap().map((k, v) => MapEntry(k.toString(), v)),
        'streak_achievements': (await Hive.openBox('streak_achievements'))
            .toMap()
            .map((k, v) => MapEntry(k.toString(), v)),
        'preferences': prefs.getKeys().fold<Map<String, dynamic>>({}, (map, k) {
          final v = prefs.get(k);
          if (v != null) map[k.toString()] = v;
          return map;
        }),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection(_streakCollection)
          .doc(uid)
          .collection(_prefsDocument)
          .doc('backup')
          .set(data);

      await setLastBackupTime(DateTime.now());
      return true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> restore() async {
    final uid = _uid();
    if (uid == null) return false;

    try {
      final doc = await FirebaseFirestore.instance
          .collection(_streakCollection)
          .doc(uid)
          .collection(_prefsDocument)
          .doc('backup')
          .get();

      if (!doc.exists) return false;

      final data = doc.data()!;

      if (data['streak'] is Map) {
        final streakBox = await Hive.openBox('reading_streak');
        for (final entry in (data['streak'] as Map).entries) {
          await streakBox.put(entry.key, entry.value);
        }
      }

      if (data['preferences'] is Map) {
        final prefs = await SharedPreferences.getInstance();
        final prefsData = data['preferences'] as Map;
        for (final entry in prefsData.entries) {
          final key = entry.key.toString();
          final value = entry.value;
          if (value is String) await prefs.setString(key, value);
          else if (value is int) await prefs.setInt(key, value);
          else if (value is double) await prefs.setDouble(key, value);
          else if (value is bool) await prefs.setBool(key, value);
          else if (value is List) await prefs.setStringList(
            key,
            value.map((e) => e.toString()).toList(),
          );
        }
      }

      await setLastRestoreTime(DateTime.now());
      return true;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> isBackupAvailable() async {
    final uid = _uid();
    if (uid == null) return false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection(_streakCollection)
          .doc(uid)
          .collection(_prefsDocument)
          .doc('backup')
          .get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }
}
