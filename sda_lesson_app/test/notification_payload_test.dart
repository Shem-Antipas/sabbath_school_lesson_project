import 'package:flutter_test/flutter_test.dart';
import 'package:sda_lesson_app/services/notification_service.dart';

void main() {
  test('daily lesson payload preserves the exact quarterly lesson and day', () {
    final payload = NotificationService.buildLessonPayload(
      lessonIndex: 'en/2026-04/01/03',
      lessonTitle: 'The Beginning of the Gospel | Part 1',
    );

    final parsed = NotificationService.parseLessonPayload(payload);

    expect(parsed, isNotNull);
    expect(parsed!.lessonIndex, 'en/2026-04/01/03');
    expect(parsed.lessonTitle, 'The Beginning of the Gospel | Part 1');
  });
}
