import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:bilisail/core/platform/audio_service_media_controls.dart';
import 'package:bilisail/core/platform/system_media_controls.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

SystemMediaState state({bool live = false, bool playing = true}) =>
    SystemMediaState(
      id: 'fixture:1',
      title: 'title',
      artist: 'author',
      phase: SystemMediaPhase.ready,
      playing: playing,
      position: const Duration(seconds: 4),
      duration: const Duration(seconds: 20),
      buffered: const Duration(seconds: 10),
      rate: 1.5,
      isLive: live,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'audio handler exposes ten-second controls and clears to idle',
    () async {
      final controls = AudioServiceMediaControls();
      addTearDown(controls.close);
      final commands = <SystemMediaCommand>[];
      controls.onCommand = (command) async => commands.add(command);
      controls.publish(state());
      expect(controls.handler.mediaItem.value?.title, 'title');
      expect(
        controls.handler.playbackState.value.controls.map((e) => e.action),
        [MediaAction.rewind, MediaAction.pause, MediaAction.fastForward],
      );
      expect(
        controls.handler.playbackState.value.systemActions,
        contains(MediaAction.seek),
      );
      expect(controls.handler.playbackState.value.speed, 1.5);
      await controls.handler.rewind();
      await controls.handler.fastForward();
      await controls.handler.pause();
      await controls.handler.play();
      await controls.handler.seek(const Duration(seconds: 8));
      await controls.handler.stop();
      expect(commands.map((c) => c.action), [
        SystemMediaAction.rewind,
        SystemMediaAction.fastForward,
        SystemMediaAction.pause,
        SystemMediaAction.play,
        SystemMediaAction.seek,
        SystemMediaAction.stop,
      ]);
      expect(commands[4].position, const Duration(seconds: 8));
      controls.publish(null);
      expect(controls.handler.mediaItem.value, isNull);
      expect(
        controls.handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      await controls.handler.play();
      expect(commands.length, 6);
    },
  );

  test(
    'live disables seek, task removal stops the owner, close rejects actions',
    () async {
      final controls = AudioServiceMediaControls();
      final commands = <SystemMediaCommand>[];
      controls.onCommand = (command) async => commands.add(command);
      controls.publish(state(live: true, playing: false));
      expect(controls.handler.mediaItem.value?.isLive, isTrue);
      expect(controls.handler.mediaItem.value?.duration, isNull);
      expect(controls.handler.playbackState.value.systemActions, isEmpty);
      expect(
        controls.handler.playbackState.value.controls.map((e) => e.action),
        [MediaAction.play],
      );
      await controls.handler.rewind();
      await controls.handler.fastForward();
      expect(
        controls.handler.playbackState.value.updatePosition,
        Duration.zero,
      );
      await controls.handler.seek(const Duration(seconds: 8));
      expect(commands, isEmpty);
      await controls.handler.onTaskRemoved();
      expect(commands.single.action, SystemMediaAction.stopAll);
      await controls.close();
      await controls.handler.play();
      expect(commands.length, 1);
    },
  );
}
