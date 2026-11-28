# iPad-only FVP playback

This checkout is a personal iPad build of BiliSail. It is not a cross-platform
release branch and does not build Android, Windows, macOS or Linux.

## Target

| Item | Value |
| --- | --- |
| Device | iPad Air 4 (A14) |
| Panel | 2360 x 1640 physical pixels |
| System | iPadOS 15.7.2 |
| App base | upstream `a1c1b51` (`1.3.1+1`) |
| Playback | vendored fvp + MDK, no media_kit |

The app declares `TARGETED_DEVICE_FAMILY = 2` and an iOS 15.0 deployment
target.

## Decoder decision

Use **VideoToolbox only**. In MDK/fvp the decoder backend name is `VT`:

```dart
const List<String> fvpIpadVideoDecoders = ['VT'];
```

`VT` is a decoder backend, not a codec. fvp still owns demuxing, buffering,
texture hand-off, seek, audio-clock and network recovery. There is no conflict
between "fix VT" and "optimise fvp": the only deliberate restriction is that a
failed VT open must not fall back to FFmpeg/dav1d. Software 4K decode cannot
sustain 2x playback on A14 and was the failure mode this fork removes.

| Source | Decision | Reason |
| --- | --- | --- |
| H.264 | VT hardware decode | Best compatibility and lowest power |
| HEVC 8/10-bit | VT hardware decode | Preferred 4K VOD source |
| Dolby Vision | HEVC-compatible path | Avoid a separate HDR texture path |
| AV1 | removed from VOD, live and download choices | A14 has no AV1 hardware decoder |

The DASH selector, live resolver and download resolver all reject AV1 before a
URL reaches MDK. A saved AV1 preference migrates to HEVC; a saved AV1 live
stream preference migrates to automatic.

## 4K and texture policy

Source decode stays at the original resolution. Only the BGRA texture handed
to Flutter is bounded to the iPad panel:

- long edge <= 2360
- short edge <= 1640
- dimensions rounded down to even pixels

This keeps the source aspect ratio while reducing each hand-off buffer from
about 33 MB (3840 x 2160 x 4) to about 12.5 MB. A four-buffer
`CVPixelBufferPool` in `native/fvp/apple/metal_texture.inc` provides back
pressure; if the pool cannot be created, the renderer falls back to one-shot
buffers instead of failing playback.

Live quality tiers are unchanged from upstream, including original/2K/4K/Dolby.
The FVP port does not silently downgrade a user's selected tier. AV1 is removed
before playback because A14 has no AV1 hardware decoder; automatic selection
otherwise follows the API stream order. The texture cap remains separate and
still applies to live and VOD.

## System controls and diagnostics

- Brightness gestures call `UIScreen.main.brightness` through the
  `bilisail/window_brightness` channel. This is the real system brightness, not
  a Flutter dimmer, and is not restored when the player closes.
- Volume gestures, sliders and shortcuts call the iOS output volume through an
  `MPVolumeView` bridge (`bilisail/system_volume`). The MDK player volume stays
  neutral so app-level and system-level attenuation do not stack.
- The realtime information tab reports the active video and audio CDN hosts.
  Unavailable native measurements are marked explicitly; they are never
  synthesized.
- Video and audio CDN entries are temporary per-session overrides. Selecting a
  CDN or live backup line never rewrites the resolver's default priority.
- The app enables `UIApplication.shared.isIdleTimerDisabled` while video or
  live playback is playing/buffering, and releases it on pause, end or
  audio-only mode.

## Pinned components

| Component | Pin |
| --- | --- |
| fvp source | `e9a6ed3` (last upstream commit before FVP removal) |
| vendored fvp package | 0.40.0, `e81637411c58a9ae28de246ee73ad06e3418f10e` |
| MDK Apple SDK | 0.39.0, `mdk-sdk-apple.tar.xz` |
| MDK SHA-256 | `1f6ec282787a9dbbcd7b4a2b8ca649c43605f35524ad8d83e8df5c2a670b855e` |

The fvp plugin registers only iOS. `third_party/fvp` contains `darwin`, `ios`
and `lib`; desktop, Android and OHOS platform directories are absent.

## Syncing a new upstream version

1. Merge or rebase the new upstream release into this branch. Keep upstream
   files outside the playback path first, before touching the port.
2. Copy the FVP files listed below. Do not copy a version that reintroduces
   media_kit or a full cross-platform `PlayerEngine`.
3. Compile against the new `PlaybackBackend` contract. The iPad backend
   currently implements:
   - `prepare(ValidatedSource, PlaybackOperation, {onLiveLoaded})`
   - `BackendEventKind.networkError`
   - `PlayerFailureKind.networkOpen`
4. Check `PlaybackMediaKind.liveFlv` / `liveHls`, `LiveStreamPreference`,
   `OpenOptions.maxBufferAhead`, `PlayerPlaybackInformation` and
   `PlayerDiagnosticEvent` field-by-field. These are the usual interface
   breakpoints.
5. Re-apply the VT-only decoder list and the AV1 filters in
   `dash_media_selection.dart`, `api_content_playback_repository.dart` and
   `api_download_source_repository.dart`.
6. Run `tool/prepare-fvp-apple.py`; it verifies the upstream
   `FvpPlugin.mm` SHA-256 and refuses to patch unknown source.
7. Run `flutter pub get` on macOS, `pod install`, `flutter analyze`, then a
   release device build. Never hand-edit `pubspec.lock`.

On Windows or macOS, run the fast guardrail before a long build:

```bash
python tool/check-ipad-port.py
```

### Files owned by the port

```
ios/Podfile
ios/Runner/AppDelegate.swift
native/fvp/
third_party/fvp/
tool/prepare-fvp-apple.py
tool/check-ipad-port.py
packages/bili_player/lib/src/fvp_*.dart
packages/bili_player/lib/src/player_contract.dart   (contract compatibility)
packages/bili_player/src/fvp_audio_activity.*
packages/bili_player/hook/build.dart
packages/bili_player/third_party/mdk/
```

`packages/bili_player/lib/src/shared_player_engine.dart` is upstream source
lifecycle code. Keep it unless an upstream contract change requires an adapter;
do not fork it wholesale.

## Build

On a Mac with Xcode, CocoaPods and the Flutter revision in `.flutter-version`:

```bash
cd ipad
flutter pub get
cd ios
MDK_BASE_URL='https://ghfast.top/https://github.com/wang-bin/mdk-sdk/releases/download/v0.39.0' pod install
cd ..
flutter analyze
flutter build ios --release --no-codesign
```

GitHub mirrors rotate. If `ghfast.top` is slow, replace it with another mirror
that preserves the full path. The podspec always verifies the SHA-256, so a
mirror cannot silently change the SDK bytes.

## Device test matrix

- 4K HEVC VOD at 1x/2x/3x hold-to-speed, 30-60 minutes, watch memory.
- 1080P H.264 and HEVC VOD.
- 4K H.264 where available; confirm the texture is capped and playback is stable.
- Live HLS and FLV at the original, 1080P, 2K and 4K tiers; confirm the
  requested `qn` is preserved and AV1-only rooms fall back to H.264/HEVC.
- Live short network loss, CDN line switch, streamer offline, repeated reconnect.
- Pause/resume, seek, quality switch, fullscreen, PiP, background audio.
- Brightness gestures change the system brightness slider; volume gestures,
  sliders and shortcuts change the system output volume. Verify hardware
  buttons agree and there is no Flutter dimmer overlay.
- The information tab shows the active video and audio CDN hosts; a CDN switch
  must update the host instead of retaining the old stream.
- Playback information must report `fvp / MDK` and actual decoder `VT`, never
  FFmpeg or dav1d.
- Watch for first-frame delay or sustained frame loss from the four-buffer pool;
  if it appears, measure before changing the pool size.

## Known boundaries

- No iOS build or device test can run on the Windows workstation used to create
  this fork. `flutter analyze` and the release build must be run on macOS.
- `pubspec.lock` must be regenerated on macOS after the local fvp dependency is
  resolved.
- Dolby Vision is treated as HEVC compatibility, not a guaranteed HDR output.
- Desktop-specific files that remain in the upstream tree are not part of the
  iPad entrypoint; `lib/main.dart`, `AppDependencies` and `BiliApp` no longer
  import the detached macOS/Windows windowing implementation.
