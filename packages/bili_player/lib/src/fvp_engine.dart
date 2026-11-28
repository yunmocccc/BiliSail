import 'fvp_backend.dart';
import 'fvp_native_player.dart';
import 'player_diagnostics.dart';
import 'shared_player_engine.dart';

/// MDK/FVP entrypoint for the iPad-only build.
///
/// The engine keeps the shared source lifecycle and only swaps the native
/// backend, so upstream playback fixes continue to apply without touching
/// platform code.
final class FvpEngine extends SharedPlayerEngine {
  factory FvpEngine({
    void Function(PlayerDiagnosticEvent)? onDiagnostic,
    Future<FvpPlayerPort> Function()? createPlayer,
  }) {
    late final FvpEngine engine;
    NativeReadinessStage? readinessStage;
    engine = FvpEngine._(
      seekCoalescingDelay: createPlayer == null
          ? const Duration(milliseconds: 40)
          : Duration.zero,
      onDiagnostic: (event) {
        if (event.kind == PlayerDiagnosticKind.openStarted ||
            event.kind == PlayerDiagnosticKind.openReady) {
          readinessStage = null;
        }
        onDiagnostic?.call(
          PlayerDiagnosticEvent(
            kind: event.kind,
            snapshot: event.snapshot,
            readinessStage: readinessStage,
            failureKind: event.failureKind,
            nativeError: event.nativeError,
            nativeErrorCode: event.nativeErrorCode,
            stallReason: event.stallReason,
            stalledFor: event.stalledFor,
            audioPosition: event.audioPosition,
            nativeRead: event.nativeRead,
          ),
        );
      },
      createBackend: () => FvpBackend(
        createPlayer: createPlayer ?? createFvpNativePlayer,
        onStage: (stage) {
          readinessStage = stage;
          onDiagnostic?.call(
            PlayerDiagnosticEvent(
              kind: PlayerDiagnosticKind.openStageChanged,
              snapshot: engine.currentSnapshot,
              readinessStage: stage,
            ),
          );
        },
      ),
    );
    return engine;
  }

  FvpEngine._({
    required super.createBackend,
    super.onDiagnostic,
    required super.seekCoalescingDelay,
  }) : super(schemes: const {'http', 'https', 'file'});

  // Preserve the historical direct-constructor normalization. The configurable
  // application entrypoint normalizes before selecting a backend.
  @override
  Future<void> seek(Duration target) =>
      super.seek(target < Duration.zero ? Duration.zero : target);
}
