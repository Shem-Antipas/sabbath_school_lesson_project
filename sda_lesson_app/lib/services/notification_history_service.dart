import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AppNotification {
  final String id;
  final String title;
  final String body;
  final DateTime timestamp;
  final bool isRead;
  final String? payload;

  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.timestamp,
    this.isRead = false,
    this.payload,
  });

  AppNotification copyWith({bool? isRead}) {
    return AppNotification(
      id: id,
      title: title,
      body: body,
      timestamp: timestamp,
      isRead: isRead ?? this.isRead,
      payload: payload,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'timestamp': timestamp.millisecondsSinceEpoch,
    'isRead': isRead,
    if (payload != null) 'payload': payload,
  };

  factory AppNotification.fromJson(Map<String, dynamic> json) =>
      AppNotification(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          json['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
        ),
        isRead: json['isRead'] as bool? ?? false,
        payload: json['payload'] as String?,
      );
}

class NotificationHistoryService {
  static const String _storageKey = 'in_app_notifications_v2';
  static const int _maxNotifications = 50;

  static Future<List<AppNotification>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = json.decode(raw) as List;
      return list
          .map((e) => AppNotification.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<AppNotification> notifications) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = notifications.take(_maxNotifications).toList();
    await prefs.setString(_storageKey, json.encode(trimmed.map((n) => n.toJson()).toList()));
  }

  /// Removes duplicates for the same day + payload, keeping only the latest.
  /// This cleans up stale schedule-time entries from previous app versions.
  static Future<void> deduplicate() async {
    final notifications = await load();
    final seen = <String>{};
    final deduped = <AppNotification>[];
    for (final n in notifications) {
      final key = '${_dayKey(n.timestamp)}|${n.payload ?? ''}';
      if (seen.contains(key)) continue;
      seen.add(key);
      deduped.add(n);
    }
    if (deduped.length != notifications.length) await save(deduped);
  }

  static String _dayKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static Future<void> addNotification({
    required String title,
    required String body,
    String? payload,
    String? id,
    DateTime? timestamp,
  }) async {
    final notifications = await load();
    final ts = timestamp ?? DateTime.now();
    final dayKey = _dayKey(ts);
    final dupKey = '$dayKey|${payload ?? ''}';

    // Remove any existing entry for the same day + payload (dedupe)
    notifications.removeWhere(
      (n) => '${_dayKey(n.timestamp)}|${n.payload ?? ''}' == dupKey,
    );

    notifications.insert(
      0,
      AppNotification(
        id: id ?? ts.millisecondsSinceEpoch.toString(),
        title: title,
        body: body,
        timestamp: ts,
        payload: payload,
      ),
    );
    await save(notifications);
  }

  static Future<void> markReadByPayload(String payload) async {
    final notifications = await load();
    var changed = false;
    final updated = notifications.map((n) {
      if (!n.isRead && n.payload == payload) {
        changed = true;
        return n.copyWith(isRead: true);
      }
      return n;
    }).toList();
    if (changed) await save(updated);
  }

  static Future<void> markAsRead(String id) async {
    final notifications = await load();
    final updated = notifications.map((n) {
      if (n.id == id) return n.copyWith(isRead: true);
      return n;
    }).toList();
    await save(updated);
  }

  static Future<void> markAllAsRead() async {
    final notifications = await load();
    final updated = notifications.map((n) => n.copyWith(isRead: true)).toList();
    await save(updated);
  }

  static Future<int> unreadCount() async {
    final notifications = await load();
    return notifications.where((n) => !n.isRead).length;
  }
}
