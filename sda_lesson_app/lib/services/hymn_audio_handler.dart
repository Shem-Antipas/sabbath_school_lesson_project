import 'dart:async';
import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:audioplayers/audioplayers.dart';

HymnAudioHandler? _hymnAudioHandler;
final Uri _hymnNotificationArtUri = Uri.parse(
  'android.resource://adventist.study.hub/mipmap/launcher_icon',
);

HymnAudioHandler get hymnAudioHandler {
  return _hymnAudioHandler ??= HymnAudioHandler();
}

Future<HymnAudioHandler> initHymnAudioHandler() async {
  final existing = _hymnAudioHandler;
  if (existing != null) return existing;

  final handler = await AudioService.init(
    builder: HymnAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'adventist.study.hub.audio.playback',
      androidNotificationChannelName: 'Hymn Playback',
      androidNotificationIcon: 'mipmap/launcher_icon',
      notificationColor: Color(0xFF06275C),
      androidNotificationOngoing: false,
    ),
  );
  _hymnAudioHandler = handler;
  return handler;
}

class HymnAudioHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  HymnAudioHandler() {
    _player.onDurationChanged.listen((duration) {
      _duration = duration;
      final item = mediaItem.value;
      if (item != null) {
        mediaItem.add(item.copyWith(duration: duration));
      }
      _emitPlaybackState();
    });

    _player.onPositionChanged.listen((position) {
      _position = position;
      _emitPlaybackState();
    });

    _player.onPlayerStateChanged.listen((state) {
      _emitPlaybackState(
        processingState: _processingStateFor(state),
        playing: state == PlayerState.playing,
      );
    });

    _player.onPlayerComplete.listen((_) {
      _position = Duration.zero;
      _emitPlaybackState(
        processingState: AudioProcessingState.completed,
        playing: false,
      );
    });
  }

  Stream<Duration> get positionStream => _player.onPositionChanged;
  Stream<Duration> get durationStream => _player.onDurationChanged;

  Stream<bool> get playingStream =>
      playbackState.map((state) => state.playing).distinct();

  Stream<bool> get stoppedStream => playbackState
      .map(
        (state) =>
            state.processingState == AudioProcessingState.idle &&
            !state.playing,
      )
      .distinct();

  Stream<bool> get completedStream => playbackState
      .map((state) => state.processingState == AudioProcessingState.completed)
      .distinct();

  Future<void> playAsset({
    required String assetPath,
    required String hymnNumber,
    required String title,
  }) async {
    _position = Duration.zero;
    _duration = Duration.zero;

    final item = MediaItem(
      id: 'hymn-$hymnNumber',
      album: 'Hymns',
      title: title,
      artist: 'Hymn #$hymnNumber',
      artUri: _hymnNotificationArtUri,
      displaySubtitle: 'Hymns • #$hymnNumber',
      extras: {'assetPath': assetPath},
    );

    mediaItem.add(item);
    queue.add([item]);
    _emitPlaybackState(
      processingState: AudioProcessingState.loading,
      playing: false,
    );

    await _player.stop();
    await _player.play(AssetSource(assetPath));
    _emitPlaybackState(
      processingState: AudioProcessingState.ready,
      playing: true,
    );
  }

  @override
  Future<void> play() async {
    if (_player.state == PlayerState.completed) {
      await _player.seek(Duration.zero);
    }
    await _player.resume();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
    _position = position;
    _emitPlaybackState();
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    _position = Duration.zero;
    _duration = Duration.zero;
    mediaItem.add(null);
    queue.add(const []);
    _emitPlaybackState(
      processingState: AudioProcessingState.idle,
      playing: false,
    );
  }

  @override
  Future<void> onTaskRemoved() => stop();

  @override
  Future<void> onNotificationDeleted() => stop();

  @override
  Future<void> customAction(String name, [Map<String, dynamic>? extras]) async {
    if (name == 'dispose') {
      await _player.dispose();
    }
  }

  AudioProcessingState _processingStateFor(PlayerState state) {
    return switch (state) {
      PlayerState.playing || PlayerState.paused => AudioProcessingState.ready,
      PlayerState.completed => AudioProcessingState.completed,
      PlayerState.stopped => AudioProcessingState.idle,
      PlayerState.disposed => AudioProcessingState.idle,
    };
  }

  void _emitPlaybackState({
    AudioProcessingState? processingState,
    bool? playing,
  }) {
    final isPlaying = playing ?? _player.state == PlayerState.playing;
    final resolvedState = processingState ?? _processingStateFor(_player.state);
    final isIdle = resolvedState == AudioProcessingState.idle;

    playbackState.add(
      playbackState.value.copyWith(
        controls: isIdle
            ? const []
            : [if (isPlaying) MediaControl.pause else MediaControl.play],
        androidCompactActionIndices: isIdle ? const [] : const [0],
        systemActions: isIdle ? const {} : const {MediaAction.seek},
        processingState: resolvedState,
        playing: isPlaying,
        updatePosition: _position,
        bufferedPosition: _duration,
        speed: 1,
      ),
    );
  }
}
