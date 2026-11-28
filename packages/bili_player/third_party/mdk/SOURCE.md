# MDK 0.39 public C headers

The checked-in `Player.h`, `global.h`, `RenderAPI.h` and `AudioFrame.h` are
unmodified public C API headers from the official MDK v0.39.0 release:

https://github.com/wang-bin/mdk-sdk/releases/tag/v0.39.0

They contain platform-neutral struct and function-pointer declarations used to
compile the audio-activity helper. The iPad app links only the Apple
`mdk.xcframework` from `mdk-sdk-apple.tar.xz`, whose SHA-256 is pinned in the
root `native/fvp/assets.lock.json`. No Windows, Android, Linux or macOS MDK
binary is downloaded or linked by this fork.

The files retain their original copyright and permission notices. They are
covered by MDK's own SDK terms, not fvp's BSD license. The application
initializes the SDK through the licensed fvp Flutter integration. The helper
uses only the public `mdkPlayerAPI::onAudio` callback and owns no MDK runtime.

Header SHA-256:

- `Player.h`: `2b24b9d3b1451090b34287f0fb338ca91fb85b01e9698706234aa65a4be1ff13`
- `global.h`: `d74e9043e49161b84e09b493aec5d2d5bf911fdc7e79be0bde68d74fcad64f16`
- `RenderAPI.h`: `05a4a9836e536a2d400e772dbeda0ba3baa6628a653c1cd0f51f5f05207b2e03`
- `AudioFrame.h`: `747084a652a29c69ab381fb21719b5fd5e5ed26968c1382a2322c4a8c140a268`

The audio callback reads only each frame's public timestamp, duration and
sample-count metadata to retain the last decoded endpoint across the output
clock's EOF reset. It does not read PCM, retain frames, inspect URLs or headers,
or call Dart from the callback.

The Dart interface is generated from the project's own
`src/fvp_audio_activity.h` with ffigen 23.0.0:

```powershell
# Set LIBCLANG_PATH to libclang.dll if LLVM is outside its default locations.
dart run tool/ffigen.dart
```

The package build hook compiles the small C++17 helper with
native_toolchain_c 0.19.6. It neither links another MDK/FFmpeg nor reads audio
samples. Decoder callbacks update atomic scalar observations; Dart samples the
counter every 250 ms and reads the endpoint when classifying audio EOF.
Observation memory is retained until MDK's native destruction completes.
