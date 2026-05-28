import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

class ReadingActivityBus {
  static final StreamController<int> _controller =
      StreamController<int>.broadcast();
  static int _version = 0;

  static Stream<int> get stream async* {
    yield _version;
    yield* _controller.stream;
  }

  static void notifyChanged() {
    if (_controller.isClosed) return;
    _controller.add(++_version);
  }
}

final readingActivityProvider = StreamProvider<int>(
  (ref) => ReadingActivityBus.stream,
);
