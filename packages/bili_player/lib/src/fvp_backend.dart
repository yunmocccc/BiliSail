import 'dart:async';

import 'fvp_native_player.dart';
import 'fvp_video_decoders.dart';
import 'fvp_video_output.dart';
import 'native_readiness.dart';
import 'playback_backend.dart';
import 'player_contract.dart';
import 'player_diagnostics.dart';
import 'player_playback_information.dart';
import 'validated_source.dart';
import 'video_output.dart';

/// MDK commands and observations for the in-process iPad player.
final class FvpBackend implements PlaybackBackend, ReusablePlaybackBackend {
  FvpBackend({required this.createPlayer, this.onStage});

  final Future<FvpPlayerPort> Function() createPlayer;
  final void Function(NativeReadinessStage)? onStage;
  final _output = FvpVideoOutput();
  final _events = StreamController<BackendEvent>.broadcast(sync: true);
  Future<FvpPlayerPort>? _creating;
  FvpPlayerPort? _player;
  StreamSubscription<FvpNativeStatus>? _subscription;
  Timer? _sampler;
  Future<void>? _disposal;
  PlaybackOperation? _preparation;
  ValidatedSource? _lastPlan;
  int _sourceRevision = 0;
  bool _disposed = false;
  bool _nativeEnded = false;
  bool _live = false;
  double _volume = 0, _gain = 0;
  Duration _duration = Duration.zero;

  @override
  VideoOutput get videoOutput => _output;
  @override
  Stream<BackendEvent> get events => _events.stream;
  @override
  Duration get seekTimeout => const Duration(seconds: 15);

  @override
  Future<PreparedTracks> prepare(
    ValidatedSource plan,
    PlaybackOperation operation, {
    Future<void> Function()? onLiveLoaded,
  }) async {
    final revision = ++_sourceRevision;
    _lastPlan = plan;
    _live = plan.live;
    _preparation = operation;
    try {
      if (_player == null) {
        final creating = _creating = createPlayer().then((player) {
          _player = player;
          return player;
        });
        await operation.wait(creating);
        _creating = null;
      }
      final player = _player!;
      _subscription = player.statuses.listen((status) {
        if (_disposed || revision != _sourceRevision) return;
        _handleStatus(status, player);
      });
      onStage?.call(NativeReadinessStage.tracks);
      operation.check();
      final info = await operation.wait(
        player.prepare(
          plan.media,
          plan.audio,
          plan.options,
          silent: plan.silent,
          isLive: plan.live,
        ),
      );
      _dimensions = info.dimensions;
      _duration = info.duration;
      _volume = plan.options.volume;
      _gain = plan.options.audioGainDb;
      await operation.wait(_applyVolume());
      // Live autoplay may start the native pipeline from this callback. It runs
      // after the tracks are prepared but before video readiness confirmation,
      // so the first-frame wait never seeks a moving live edge.
      if (onLiveLoaded != null) await operation.wait(onLiveLoaded());
      _sampler ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _emitSample(),
      );
      return PreparedTracks(
        hasVideo: info.hasVideo,
        hasAudio: info.hasAudio,
        externalAudioSelected: plan.audio != null && info.hasAudio,
        duration: info.duration,
        position: plan.options.startPosition,
        dimensions: info.dimensions,
      );
    } catch (error, stack) {
      if (operation.isCancelled || _disposed) rethrow;
      if (error is PlayerFailure) rethrow;
      Error.throwWithStackTrace(
        PlayerFailure(
          _live
              ? PlayerFailureKind.networkOpen
              : PlayerFailureKind.nativePlayback,
          _live ? '直播连接中断，正在恢复' : '无法打开此视频',
          operation.generation,
        ),
        stack,
      );
    }
  }

  void _handleStatus(FvpNativeStatus status, FvpPlayerPort player) {
    if (status == FvpNativeStatus.ended) _nativeEnded = true;
    switch (status) {
      case FvpNativeStatus.buffering:
        _events.add(
          const BackendEvent(BackendEventKind.buffering, value: true),
        );
      case FvpNativeStatus.buffered:
        _events.add(
          const BackendEvent(BackendEventKind.buffering, value: false),
        );
      case FvpNativeStatus.networkError:
        _events.add(const BackendEvent(BackendEventKind.networkError));
      case FvpNativeStatus.ended:
        if (_live) {
          // A live HTTP reader that stops advancing is a read termination, not
          // a finished video. The shared engine turns it into bounded recovery.
          _events.add(const BackendEvent(BackendEventKind.networkError));
        }
        _events.add(
          BackendEvent(
            BackendEventKind.ended,
            position: Duration(milliseconds: player.positionMilliseconds),
          ),
        );
      case FvpNativeStatus.invalid:
        if (_live) {
          _events.add(const BackendEvent(BackendEventKind.networkError));
        }
        _events.add(const BackendEvent(BackendEventKind.failure));
      case FvpNativeStatus.audioEnded:
        _events.add(
          const BackendEvent(
            BackendEventKind.failure,
            failureKind: PlayerFailureKind.audioOutput,
          ),
        );
    }
  }

  void _emitSample() {
    final player = _player;
    if (_disposed || player == null) return;
    final position = Duration(
      milliseconds: player.positionMilliseconds.clamp(0, 1 << 53),
    );
    final ahead = Duration(
      milliseconds: player.bufferedMilliseconds.clamp(0, 1 << 53),
    );
    _events.add(
      BackendEvent(
        BackendEventKind.sample,
        position: position,
        duration: _live ? Duration.zero : _duration,
        buffered: position + ahead,
      ),
    );
  }

  @override
  Duration? get buffered {
    final player = _player;
    if (player == null) return null;
    final position = Duration(
      milliseconds: player.positionMilliseconds.clamp(0, 1 << 53),
    );
    final ahead = Duration(
      milliseconds: player.bufferedMilliseconds.clamp(0, 1 << 53),
    );
    return position + ahead;
  }

  VideoDimensions? _dimensions;

  @override
  Future<VideoDimensions?> confirmVideo(PlaybackOperation operation) async {
    final player = _player!;
    onStage?.call(NativeReadinessStage.videoOutput);
    operation.check();
    final texture = await operation.wait(player.createTexture());
    if (texture < 0) throw StateError('Video output unavailable');
    final dimensions = _dimensions;
    if (dimensions == null) throw StateError('Video did not decode');
    _output.bind(texture, ipadFvpTextureSize(dimensions) ?? dimensions);
    onStage?.call(NativeReadinessStage.videoDecode);
    operation.check();
    if (!await operation.wait(player.confirmVideoFrame())) {
      throw StateError('Video did not render');
    }
    return dimensions;
  }

  @override
  Future<void> confirmAudio(PlaybackOperation operation) async {
    onStage?.call(NativeReadinessStage.externalAudio);
    operation.check();
    if (!await operation.wait(_player!.confirmAudio())) {
      throw StateError('Audio did not decode');
    }
  }

  @override
  Future<void> confirmPresentation(PlaybackOperation operation) =>
      operation.wait(_output.confirmFrame());

  @override
  Future<void> play() async => _player!.play();

  @override
  Future<bool> pauseAndWait() async {
    final player = _player;
    if (player is FvpPauseConfirmationPort) {
      return (player as FvpPauseConfirmationPort).pauseAndConfirm();
    }
    await player?.pauseAndWait();
    // MDK keeps EOF stopped; its pause request cannot acknowledge that a
    // surviving companion audio pipe has stopped too.
    return !_nativeEnded;
  }

  @override
  Future<void> setRate(double rate) async => _player!.setRate(rate);

  Future<void> _applyVolume() async => _player!.setVolume(_volume, _gain);

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    await _applyVolume();
  }

  @override
  Future<void> setGainDb(double gainDb) async {
    _gain = gainDb;
    await _applyVolume();
  }

  @override
  Future<Duration> seekTo(Duration target, PlaybackOperation operation) async {
    final position = await operation.wait(_player!.seek(target));
    if (position == -2) throw const SourceSuperseded();
    if (position < 0) throw StateError('MDK seek failed ($position)');
    _nativeEnded = false;
    return Duration(milliseconds: position);
  }

  @override
  Future<void> cancelSeek() async => await _player?.cancelSeek();

  @override
  void interrupt() {
    ++_sourceRevision;
    _sampler?.cancel();
    _sampler = null;
    _preparation?.cancel();
    _player?.interrupt();
  }

  @override
  Future<PlayerPlaybackInformation?> inspectPlaybackInformation(
    int generation,
  ) async {
    final player = _player;
    if (player is FvpInformationPort) {
      return (player as FvpInformationPort).inspectPlaybackInformation(
        generation: generation,
        audioGainDb: _gain,
      );
    }
    return PlayerPlaybackInformation(
      generation: generation,
      backend: 'fvp / MDK',
      audioGainDb: _gain,
    );
  }

  @override
  bool canReuse(ValidatedSource plan) =>
      !_disposed &&
      _player is FvpReusablePlayerPort &&
      _lastPlan?.audioOnly == plan.audioOnly &&
      _lastPlan?.silent == plan.silent &&
      (_lastPlan?.audio != null) == (plan.audio != null);

  @override
  Future<void> resetForNextSource(PlaybackOperation operation) async {
    ++_sourceRevision;
    _sampler?.cancel();
    _sampler = null;
    await _subscription?.cancel();
    _subscription = null;
    _output.clear();
    await operation.wait(
      (_player as FvpReusablePlayerPort).resetForNextSource(),
    );
    _nativeEnded = false;
    _dimensions = null;
    _duration = Duration.zero;
  }

  @override
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    interrupt();
    _disposed = true;
    _output.clear();
    await _subscription?.cancel();
    final creating = _creating;
    if (creating != null) {
      try {
        await creating;
      } on Object {
        /* No native resource was returned. */
      }
    }
    if (_player case final player?) {
      await player.dispose().timeout(const Duration(seconds: 10));
    }
    _player = null;
    _output.dispose();
    await _events.close();
  }
}
