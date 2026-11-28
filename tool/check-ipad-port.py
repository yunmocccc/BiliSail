"""Fast textual guardrails for the iPad-only FVP port.

This intentionally does not replace Flutter analyze, an iOS build or device
tests. It catches the porting invariants that are easy to lose during an
upstream merge.
"""

from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parent.parent


def read(relative: str) -> str:
    path = ROOT / relative
    if not path.is_file():
        raise SystemExit(f"missing required file: {relative}")
    return path.read_text(encoding="utf-8")


def require(relative: str, *needles: str) -> None:
    text = read(relative)
    missing = [needle for needle in needles if needle not in text]
    if missing:
        raise SystemExit(
            f"{relative} is missing iPad-port invariant(s): {', '.join(missing)}"
        )


def main() -> None:
    require(
        "packages/bili_player/lib/src/fvp_video_decoders.dart",
        "fvpIpadVideoDecoders = ['VT']",
        "ipadFvpMaxTextureLongEdge = 2360",
        "ipadFvpMaxTextureShortEdge = 1640",
    )
    require(
        "lib/features/playback/data/dash_media_selection.dart",
        "VideoCodecPreference.av1",
    )
    require(
        "lib/features/playback/data/api_content_playback_repository.dart",
        "VideoCodecPreference.av1",
    )
    require(
        "lib/features/downloads/data/api_download_source_repository.dart",
        "VideoCodecPreference.av1",
    )
    require(
        "native/fvp/apple/metal_texture.inc",
        "kMetalTexturePoolLimit = 4",
        "CVPixelBufferPoolCreatePixelBuffer",
        "std::atomic<uint64_t> revision",
    )
    require(
        "tool/prepare-fvp-apple.py",
        "textureFrameAvailable",
        "[mtex_ invalidate]",
        "SOURCE_SHA256",
    )
    require(
        "ios/Runner/AppDelegate.swift",
        "bilisail/window_brightness",
        "UIScreen.main.brightness",
        "bilisail/system_volume",
        "MPVolumeView",
        "bilisail/screen_wake",
        "isIdleTimerDisabled",
    )
    require(
        "lib/core/platform/system_volume_service.dart",
        "class SystemVolumeService",
        "bilisail/system_volume",
    )
    require(
        "lib/features/playback/application/playback_information_controller.dart",
        "videoCdn",
        "audioCdn",
        "videoCdnOptions",
    )
    require(
        "lib/features/playback/application/playback_session.dart",
        "changeVideoCdn",
        "_syncScreenWake",
    )
    require(
        "lib/core/platform/screen_wake_service.dart",
        "class ScreenWakeService",
        "bilisail/screen_wake",
    )
    require(
        "lib/features/settings/domain/app_settings.dart",
        "10000: '原画'",
        "15000: '2K'",
        "20000: '4K'",
        "30000: '杜比'",
    )
    publish = read("pubspec.yaml")
    if "media_kit:" in publish or "media_kit_video:" in publish:
        raise SystemExit("pubspec.yaml still contains media_kit dependencies")
    print("iPad port invariants: OK")


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as error:
        print(f"iPad port check failed: {error}", file=sys.stderr)
        raise SystemExit(1)
