import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/streak_achievements_service.dart';

class ReadingActivityBus {
  static final StreamController<int> _controller =
      StreamController<int>.broadcast();
  static int _version = 0;

  static final StreamController<List<StreakAchievement>> _achievementController =
      StreamController<List<StreakAchievement>>.broadcast();

  static Stream<int> get stream async* {
    yield _version;
    yield* _controller.stream;
  }

  static Stream<List<StreakAchievement>> get achievementStream =>
      _achievementController.stream;

  static void notifyChanged() {
    if (_controller.isClosed) return;
    _controller.add(++_version);
  }

  static void notifyAchievements(List<StreakAchievement> achievements) {
    if (_achievementController.isClosed) return;
    _achievementController.add(achievements);
  }
}

final streakAchievementsProvider = StreamProvider<List<StreakAchievement>>(
  (ref) => ReadingActivityBus.achievementStream,
);

final unlockedAchievementsProvider = FutureProvider<Set<String>>(
  (ref) => StreakAchievementService.unlockedIds(),
);

final readingActivityProvider = StreamProvider<int>(
  (ref) => ReadingActivityBus.stream,
);
