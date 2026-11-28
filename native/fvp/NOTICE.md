# fvp / MDK playback backend (iPad only)

fvp is copyright Wang Bin and licensed under BSD-3-Clause. The unmodified
license text is included as `LICENSE-fvp.txt`. This tree vendors the iOS-only
subset of fvp 0.40.0:

https://github.com/wang-bin/fvp/tree/e81637411c58a9ae28de246ee73ad06e3418f10e

The CocoaPods build stages a verified copy of the pinned plugin in
`build/apple-plugins/ios/fvp` and replaces `MetalTexture` using
`native/fvp/apple/metal_texture.inc`. It publishes write-once IOSurfaces only
after Metal command completion and bounds the hand-off pool to four buffers.
The original BSD license, MDK command queue and SDK binaries are preserved.

MDK SDK 0.39.0 is copyright Wang Bin. The upstream author permits free use,
including commercial use, through Flutter's fvp plugin, which installs the
bundled Flutter key. The SDK has its own license; the upstream license text is
preserved in `mdk.podspec`. The only binary source for this build is the Apple
archive pinned in `assets.lock.json`:

https://github.com/wang-bin/mdk-sdk/tree/v0.39.0

The app links no Windows, Android, Linux or macOS SDK. `tool/prepare-fvp-apple.py`
accepts only the `ios` platform and refuses to patch a changed upstream source
digest.

libass is copyright the libass contributors and licensed under ISC:

https://github.com/libass/libass/blob/master/COPYING

FFmpeg, libass and other libraries bundled inside the Apple SDK retain their
separate licenses. The fvp BSD license does not replace them. The LGPL 2.1 text
is shipped as `packages/bili_mux/LICENSE-FFmpeg.txt`.

The project's audio activity observer compiles against the public MDK 0.39 C
headers `Player.h`, `global.h`, `RenderAPI.h` and `AudioFrame.h`. Their source
and hashes are recorded in `packages/bili_player/third_party/mdk/SOURCE.md`.
The helper reads only scalar timestamp/duration/sample-count metadata through
the public `mdkPlayerAPI::onAudio` callback. It owns no MDK runtime, does not
read PCM or URLs, and does not call Dart from the native callback.

The above copyright notices and permission notices are retained in all copies
or substantial portions of the software.
