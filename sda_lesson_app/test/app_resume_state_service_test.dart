import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sda_lesson_app/services/app_resume_state_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  AppResumeResource resource({
    required String type,
    int tabIndex = 2,
    Map<String, dynamic> payload = const <String, dynamic>{},
  }) {
    return AppResumeResource(
      type: type,
      tabIndex: tabIndex,
      payload: payload,
      savedAt: DateTime.now(),
    );
  }

  group('loadForLaunch', () {
    test('returns the saved resource when its tab matches the saved tab',
        () async {
      await AppResumeStateService.saveResource(
        resource(type: 'hymn', payload: {'hymnId': 42}),
      );

      final state = await AppResumeStateService.loadForLaunch();

      expect(state.tabIndex, 2);
      expect(state.resource, isNotNull);
      expect(state.resource!.type, 'hymn');
      expect(state.resource!.payload['hymnId'], 42);
    });

    test('menu becomes the stopping point after leaving the resource tab',
        () async {
      await AppResumeStateService.saveResource(
        resource(type: 'hymn', tabIndex: 2, payload: {'hymnId': 42}),
      );
      // User leaves the reader and moves to the Home menu, then kills the app.
      await AppResumeStateService.saveTabIndex(0);

      final state = await AppResumeStateService.loadForLaunch();

      // The Home menu is the stopping point; the old reader is discarded.
      expect(state.tabIndex, 0);
      expect(state.resource, isNull);

      // And it must not resurrect later when the tab matches again.
      await AppResumeStateService.saveTabIndex(2);
      final next = await AppResumeStateService.loadForLaunch();
      expect(next.resource, isNull);
    });

    test('resource is honoured while its tab is still the active one',
        () async {
      await AppResumeStateService.saveResource(
        resource(type: 'hymn', tabIndex: 2, payload: {'hymnId': 42}),
      );

      final state = await AppResumeStateService.loadForLaunch();

      expect(state.tabIndex, 2);
      expect(state.resource, isNotNull);
      expect(state.resource!.type, 'hymn');
    });

    test('a newly opened resource replaces the previous one', () async {
      await AppResumeStateService.saveResource(
        resource(type: 'hymn', payload: {'hymnId': 42}),
      );
      await AppResumeStateService.saveResource(
        resource(type: 'egw', payload: {'bookId': 'PP'}),
      );

      final state = await AppResumeStateService.loadForLaunch();
      expect(state.resource!.type, 'egw');
      expect(state.resource!.payload['bookId'], 'PP');
    });

    test('reports pausedAgo when the process died while backgrounded',
        () async {
      await AppResumeStateService.markPaused();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final state = await AppResumeStateService.loadForLaunch();

      expect(state.pausedAgo, isNotNull);
      expect(state.pausedAgo!, lessThan(AppResumeStateService.quickResumeWindow));

      // The marker is consumed by the launch: a following cold start without
      // a background kill must not look like a quick resume.
      final next = await AppResumeStateService.loadForLaunch();
      expect(next.pausedAgo, isNull);
    });
  });

  group('clearResourceIfMatches', () {
    test('clears when type, identity, and session all match', () async {
      final session = AppResumeStateService.claimResumeSession();
      await AppResumeStateService.saveResource(
        resource(type: 'devotional', payload: {'bookId': 'AG'}),
        session: session,
      );

      await AppResumeStateService.clearResourceIfMatches(
        type: 'devotional',
        idKey: 'bookId',
        idValue: 'AG',
        session: session,
      );

      final state = await AppResumeStateService.loadForLaunch();
      expect(state.resource, isNull);
    });

    test('does not clear when the payload identity differs', () async {
      final session = AppResumeStateService.claimResumeSession();
      await AppResumeStateService.saveResource(
        resource(type: 'hymn', payload: {'hymnId': 42}),
        session: session,
      );

      await AppResumeStateService.clearResourceIfMatches(
        type: 'hymn',
        idKey: 'hymnId',
        idValue: '7',
        session: session,
      );

      final state = await AppResumeStateService.loadForLaunch();
      expect(state.resource, isNotNull);
      expect(state.resource!.payload['hymnId'], 42);
    });

    test('does not clear when a newer reader session owns the state',
        () async {
      // Simulates stacked readers: an older screen (session A) is disposed
      // after a newer screen (session B) has saved its own state — e.g. an
      // EGW book opened from inside a devotional.
      final olderSession = AppResumeStateService.claimResumeSession();
      await AppResumeStateService.saveResource(
        resource(type: 'devotional', payload: {'bookId': 'AG'}),
        session: olderSession,
      );

      final newerSession = AppResumeStateService.claimResumeSession();
      await AppResumeStateService.saveResource(
        resource(type: 'egw', payload: {'bookId': 'PP'}),
        session: newerSession,
      );

      // The older screen closes underneath — must not wipe the newer state.
      await AppResumeStateService.clearResourceIfMatches(
        type: 'devotional',
        idKey: 'bookId',
        idValue: 'AG',
        session: olderSession,
      );

      var state = await AppResumeStateService.loadForLaunch();
      expect(state.resource, isNotNull);
      expect(state.resource!.type, 'egw');

      // The newer (top-most) screen closes — now the clear goes through.
      await AppResumeStateService.clearResourceIfMatches(
        type: 'egw',
        idKey: 'bookId',
        idValue: 'PP',
        session: newerSession,
      );

      state = await AppResumeStateService.loadForLaunch();
      expect(state.resource, isNull);
    });
  });
}
