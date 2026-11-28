import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';

import 'system_media_controls.dart';

Future<SystemMediaControls> createSystemMediaControls() async {
  final controls = AudioServiceMediaControls();
  controls._errors = AudioService.asyncError.listen(
    (_) => reportSystemMediaFailure(),
  );
  try {
    await AudioService.init(
      builder: () => controls.handler,
      config: const AudioServiceConfig(
        preloadArtwork: false,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
  } catch (_) {
    await controls.close();
    rethrow;
  }
  return controls;
}

final class AudioServiceMediaControls extends SystemMediaControls {
  AudioServiceMediaControls() {
    handler = _MediaHandler(this);
  }

  late final BaseAudioHandler handler;
  SystemMediaState? _state;
  Object? _metadata;
  bool _closed = false;
  StreamSubscription<Object>? _errors;

  @override
  void publish(SystemMediaState? state) {
    if (_closed) return;
    _state = state;
    if (state == null) {
      _metadata = null;
      handler.mediaItem.add(null);
      handler.playbackState.add(PlaybackState());
      return;
    }
    final metadata = (
      state.id,
      state.title,
      state.artist,
      state.artUri,
      state.duration,
      state.isLive,
    );
    if (_metadata != metadata) {
      _metadata = metadata;
      handler.mediaItem.add(
        MediaItem(
          id: state.id,
          title: state.title,
          artist: state.artist,
          album: 'BiliSail',
          artUri: state.artUri,
          duration: state.isLive ? null : state.duration,
          isLive: state.isLive,
        ),
      );
    }
    handler.playbackState.add(
      PlaybackState(
        controls: [
          if (state.canSeek)
            const MediaControl(
              androidIcon: 'drawable/ic_media_rewind_10',
              label: '后退 10 秒',
              action: MediaAction.rewind,
            ),
          state.playing ? MediaControl.pause : MediaControl.play,
          if (state.canSeek)
            const MediaControl(
              androidIcon: 'drawable/ic_media_forward_10',
              label: '前进 10 秒',
              action: MediaAction.fastForward,
            ),
        ],
        androidCompactActionIndices: state.canSeek
            ? const [0, 1, 2]
            : const [0],
        systemActions: {if (state.canSeek) MediaAction.seek},
        processingState: switch (state.phase) {
          SystemMediaPhase.loading => AudioProcessingState.loading,
          SystemMediaPhase.ready => AudioProcessingState.ready,
          SystemMediaPhase.buffering => AudioProcessingState.buffering,
          SystemMediaPhase.completed => AudioProcessingState.completed,
          SystemMediaPhase.failed => AudioProcessingState.error,
        },
        playing: state.playing,
        updatePosition: state.isLive ? Duration.zero : state.position,
        bufferedPosition: state.isLive ? Duration.zero : state.buffered,
        speed: state.rate,
        errorCode: state.phase == SystemMediaPhase.failed ? 1 : null,
        errorMessage: state.phase == SystemMediaPhase.failed ? '视频播放失败' : null,
      ),
    );
  }

  Future<void> _command(SystemMediaAction action, [Duration? position]) async {
    final state = _state;
    if (_closed ||
        state == null ||
        ((action == SystemMediaAction.seek ||
                action == SystemMediaAction.rewind ||
                action == SystemMediaAction.fastForward) &&
            !state.canSeek)) {
      return;
    }
    await onCommand?.call(
      SystemMediaCommand(state.id, action, position: position),
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    publish(null);
    _closed = true;
    onCommand = null;
    await _errors?.cancel();
    // audio_service observes these subjects for the lifetime of the engine.
    // Keep them open until the engine exits so pending native callbacks see idle.
  }
}

final class _MediaHandler extends BaseAudioHandler {
  _MediaHandler(this.controls);
  final AudioServiceMediaControls controls;

  @override
  Future<void> play() => controls._command(SystemMediaAction.play);
  @override
  Future<void> pause() => controls._command(SystemMediaAction.pause);
  @override
  Future<void> stop() => controls._command(SystemMediaAction.stop);
  @override
  Future<void> seek(Duration position) =>
      controls._command(SystemMediaAction.seek, position);
  @override
  Future<void> rewind() => controls._command(SystemMediaAction.rewind);
  @override
  Future<void> fastForward() =>
      controls._command(SystemMediaAction.fastForward);
  @override
  Future<void> onTaskRemoved() => controls._command(SystemMediaAction.stopAll);
}

/// Notification failures must not turn a valid media source into a playback
/// failure. Report a fixed message without plugin exceptions or media URLs.
void reportSystemMediaFailure() {
  debugPrint('System media controls are unavailable.');
}
