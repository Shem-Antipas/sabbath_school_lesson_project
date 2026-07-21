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
  static const String _pendingStorageKey = 'pending_scheduled_notifications_v1';
  static const int _maxNotifications = 50;

  static Future<List<AppNotification>> load() async {
    await _promoteDuePending();

    final notifications = await _loadSavedNotifications();
    final now = DateTime.now();
    final visible = notifications
        .where((n) => !n.timestamp.isAfter(now))
        .toList();

    if (visible.length != notifications.length) {
      await _saveSavedNotifications(visible);
    }

    return visible;
  }

  static Future<List<AppNotification>> _loadSavedNotifications() async {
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

  static Future<void> _saveSavedNotifications(
    List<AppNotification> notifications,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = notifications.take(_maxNotifications).toList();
    await prefs.setString(
      _storageKey,
      json.encode(trimmed.map((n) => n.toJson()).toList()),
    );
  }

  static Future<void> save(List<AppNotification> notifications) async {
    await _saveSavedNotifications(notifications);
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

  static String _duplicateKey(AppNotification notification) =>
      '${_dayKey(notification.timestamp)}|${notification.payload ?? ''}';

  static Future<void> _insertNotification({
    required String title,
    required String body,
    String? payload,
    String? id,
    DateTime? timestamp,
  }) async {
    final notifications = await _loadSavedNotifications();
    final ts = timestamp ?? DateTime.now();
    final dupKey = '${_dayKey(ts)}|${payload ?? ''}';

    notifications.removeWhere((n) => _duplicateKey(n) == dupKey);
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
    await _saveSavedNotifications(notifications);
  }

  static Future<void> addNotification({
    required String title,
    required String body,
    String? payload,
    String? id,
    DateTime? timestamp,
  }) async {
    await _insertNotification(
      title: title,
      body: body,
      payload: payload,
      id: id,
      timestamp: timestamp,
    );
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

  // --- Pending (scheduled but not yet delivered) reminders -----------------
  //
  // flutter_local_notifications does not expose a cross-platform callback for
  // "the OS actually displayed this backgrounded local notification". To keep
  // history honest, scheduled reminders live here until their fire time has
  // passed, then they are promoted into the regular history when load() reads
  // notifications.

  static Future<List<AppNotification>> _loadPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingStorageKey);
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

  static Future<void> _savePending(List<AppNotification> pending) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _pendingStorageKey,
      json.encode(pending.map((n) => n.toJson()).toList()),
    );
  }

  static Future<void> addPendingScheduled({
    required String id,
    required String title,
    required String body,
    required DateTime scheduledFor,
    String? payload,
  }) async {
    final pending = await _loadPending();
    pending.removeWhere((n) => n.id == id);
    pending.add(
      AppNotification(
        id: id,
        title: title,
        body: body,
        timestamp: scheduledFor,
        payload: payload,
      ),
    );
    await _savePending(pending);
  }

  static Future<void> cancelPending(String id) async {
    final pending = await _loadPending();
    final next = pending.where((n) => n.id != id).toList();
    if (next.length != pending.length) {
      await _savePending(next);
    }
  }

  static Future<void> clearAllPending() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingStorageKey);
  }

  static Future<void> _promoteDuePending() async {
    final pending = await _loadPending();
    if (pending.isEmpty) return;

    final now = DateTime.now();
    final due = pending.where((n) => !n.timestamp.isAfter(now)).toList();
    if (due.isEmpty) return;

    final stillPending = pending
        .where((n) => n.timestamp.isAfter(now))
        .toList();
    if (stillPending.length != pending.length) {
      await _savePending(stillPending);
    }

    final notifications = await _loadSavedNotifications();
    for (final notification in due) {
      notifications.removeWhere(
        (n) => _duplicateKey(n) == _duplicateKey(notification),
      );
      notifications.insert(0, notification);
    }
    await _saveSavedNotifications(notifications);
  }
}
