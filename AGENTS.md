# BiliSail iPad 特化版开发约定

## 目标与范围

- 本仓库是 BiliSail 的个人 iPad-only 分支，目标设备为 iPad Air 4（A14）、
  iPadOS 15.7.2、2360 x 1640 物理像素。
- 上游基线：`a1c1b51`（`1.3.1+1`）。只维护 iOS/iPad 构建，不新增 Android、
  Windows、Linux、macOS 平台入口或发布流程。
- 播放器固定为 vendored **fvp + MDK**。不要重新引入 media_kit、libmpv、
  Windows 媒体通道或桌面独立播放窗。
- 解码后端固定为 VideoToolbox（fvp 名称 `VT`），只允许 H.264/HEVC。
  AV1 没有 A14 硬件解码，必须在进入播放器前剔除。
- 直播清晰度档位保持上游原样，不擅自降档；仅剔除 A14 无法硬解的 AV1。
  自动模式保持接口返回顺序，用户手动选择仍可请求原画/2K/4K/杜比。

先读 [iPad FVP 说明](docs/ipad-fvp.md) 和 [README](README.md)。`docs/` 下
大量 `validation/` 记录来自上游多平台时期，可能是历史事实，不代表当前构建。

## 播放架构

- 根应用通过 `PlayerEngine` / `VideoSurface` 使用播放器，不直接调用 MDK。
- `FvpEngine` 保留 `SharedPlayerEngine` 的 source 生命周期，只替换原生后端。
- `FvpBackend.prepare` 必须等待轨道准备、音量应用和 `onLiveLoaded`，再确认
  首帧；直播首帧阶段不得把移动中的直播边沿 seek 回去。
- `FvpPlayerPort` 是可测试边界。新增 native 状态先扩展端口，再在
  `fvp_backend.dart` 映射，不让 UI 直接消费 MDK 事件。
- VT 失败不回退软件解码。若需要诊断，记录 `decoder.video` 事件，真实解码器
  只能来自成功的 native 事件，不能来自偏好设置。
- AV1 过滤点：`dash_media_selection.dart`、
  `api_content_playback_repository.dart`、`api_download_source_repository.dart`。
  修改一个点时必须检查另外两个。
- 直播自动选择保持上游接口顺序；AV1 在解析入口剔除后，由 H.264/HEVC
  进入 VideoToolbox。不要为了编码偏好降低用户选择的清晰度档位。

## 纹理与内存

- `fvpIpadVideoDecoders = ['VT']`。
- 纹理长边上限 2360、短边上限 1640，保持宽高比并取偶数尺寸。
- 解码分辨率不缩放；只在 MDK 渲染到 Flutter 纹理时缩小。
- `native/fvp/apple/metal_texture.inc` 使用最多 4 个 `CVPixelBuffer`。
  池满时复用上一帧形成背压；池创建失败必须回退一次性分配。
- 不要为了“看起来更清晰”提高纹理上限。4K 源在 2360 宽面板上的额外像素
  只会增加拷贝和内存。
- 直播 reader 缓冲范围保持 `min=500ms`、`max<=4000ms`；点播保留用户缓存设置。
- 亮度手势必须调用 iOS 系统亮度；音量手势/滑块/快捷键必须调用系统输出音量，
  不得改成应用内播放器音量或叠加黑色遮罩。
- 播放信息需要同时显示当前视频 CDN 与音频 CDN 主机；原生缺失字段保留占位，
  不能伪造测量值。
- CDN/直播线路切换必须是当前会话临时覆盖，不得写回默认 CDN 优先级。直播
  线路使用主线/备线1/备线2 语义。
- 播放阶段用 `bilisail/screen_wake` 设置 `isIdleTimerDisabled`；暂停、结束、
  失败和纯音频模式必须释放，不得常亮。

## 构建与验证

当前 Windows 工作站没有 Flutter/Dart。不要声称 analyze、test 或 iOS build
通过。可做的检查是文本、Git diff、路径和 Python 工具测试。

在 macOS 上：

```bash
cd ipad
flutter pub get
cd ios
MDK_BASE_URL='https://ghfast.top/https://github.com/wang-bin/mdk-sdk/releases/download/v0.39.0' pod install
cd ..
flutter analyze
flutter build ios --release --no-codesign
```

- Flutter revision 以 `.flutter-version` 为准；`pubspec.yaml` 要求
  Flutter >= 3.50、Dart >= 3.14。
- `pubspec.lock` 必须在 macOS 执行 `flutter pub get` 后生成并提交，不能在
  Windows 手改。
- 原生播放改动至少做真机 4K HEVC 长按倍速、1080P H.264/HEVC、直播
  HLS/FLV、断网恢复和连续重连。
- 播放信息应显示 `fvp / MDK`，实际解码器 `VT (VideoToolbox)`。
- 不要用 Debug 帧率判断性能；使用 release/profile 构建。

## 代码约定

- 文件/目录 `snake_case`，类型 `UpperCamelCase`，成员 `lowerCamelCase`。
- `domain` 保持纯 Dart；播放契约在 `bili_player`，业务身份和账号留在主应用。
- 页面只消费控制器和领域状态，不直接发请求、读数据库或调用原生播放器。
- 异步操作必须有取消、超时和错误分类；旧响应不能改变新会话。
- 明确释放 StreamSubscription、Timer、Player、Texture 和文件句柄。
- 不在业务代码到处判断 OS。平台差异放在小型适配器；本分支只保留 iOS 路径。
- 修改播放状态机、seek、会话竞态或原生释放时补行为测试。
- 纯文档改动检查链接、路径和 `git diff --check`，不要假装跑过 Flutter。

## 同步上游

按 [iPad FVP 说明](docs/ipad-fvp.md) 的清单同步，不要直接覆盖以下文件：

- `lib/main.dart`
- `lib/app/dependencies.dart`
- `lib/app/bili_app.dart`
- `ios/Podfile`
- `native/fvp/*`
- `tool/prepare-fvp-apple.py`

先合并上游业务代码，再适配 `PlaybackBackend` 契约，最后重放 VT/AV1/纹理策略。
`tool/prepare-fvp-apple.py` 会校验上游 `FvpPlugin.mm` 的 SHA-256；源码变化时
必须人工审查 Metal 补丁，不要绕过校验。
