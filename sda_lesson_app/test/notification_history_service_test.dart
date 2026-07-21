import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sda_lesson_app/services/notification_history_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await NotificationHistoryService.save([]);
    await NotificationHistoryService.clearAllPending();
  });

  test('load only exposes notifications that have already fired', () async {
    final past = AppNotification(
      id: 'past-id',
      title: 'Past reminder',
      body: 'Already fired',
      timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
      payload: 'open_today_lesson',
    );
    final future = AppNotification(
      id: 'future-id',
      title: 'Future reminder',
      body: 'Not fired yet',
      timestamp: DateTime.now().add(const Duration(hours: 1)),
      payload: 'open_today_lesson',
    );

    await NotificationHistoryService.save([future, past]);

    final notifications = await NotificationHistoryService.load();
    final ids = notifications.map((n) => n.id).toList();

    expect(ids, contains('past-id'));
    expect(ids, isNot(contains('future-id')));
  });

  test(
    'promotes overdue pending reminders while keeping future ones hidden',
    () async {
      await NotificationHistoryService.addPendingScheduled(
        id: 'past-pending',
        title: 'Past pending',
        body: 'Delivered already',
        payload: 'open_today_lesson',
        scheduledFor: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      await NotificationHistoryService.addPendingScheduled(
        id: 'future-pending',
        title: 'Future pending',
        body: 'Scheduled for later',
        payload: 'open_today_lesson',
        scheduledFor: DateTime.now().add(const Duration(hours: 1)),
      );

      final notifications = await NotificationHistoryService.load();
      final ids = notifications.map((n) => n.id).toList();

      expect(ids, contains('past-pending'));
      expect(ids, isNot(contains('future-pending')));
    },
  );
}
