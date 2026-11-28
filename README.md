# BiliSail iPad 特化版

这是 [BiliSail](https://github.com/CKopoer/BiliSail) 的个人 iPad 构建分支，
只面向 **iPad Air 4（A14）/ iPadOS 15.7.2 / 2360 x 1640**。上游的多平台
构建、media_kit 播放器和桌面窗口入口不在此版本的构建路径中。

上游基线为 `a1c1b51`（`1.3.1+1`）。点播和直播统一使用 vendored fvp + MDK
0.39.0，解码后端固定为 VideoToolbox（`VT`）。

## 为什么用 FVP + VT

4K/更高画质长按倍速时，软件解码和额外的帧拷贝会把 A14 推到内存与带宽极限。
本分支恢复上游 1.2.9+1 时期的 FVP 播放路径，并做三项约束：

- H.264/HEVC 只走 VideoToolbox 硬解，VT 失败不回退 FFmpeg/dav1d。
- AV1 从点播、直播和下载候选中全部剔除；A14 没有 AV1 硬件解码。
- 解码保持源分辨率，但交给 Flutter 的 BGRA 纹理限制在 iPad 面板尺寸，
  并用 4 帧 `CVPixelBufferPool` 形成背压。

杜比视界按 HEVC 兼容层播放，不作为独立 HDR 输出目标。

## 直播策略

- 直播清晰度档位保持上游原样（含原画/2K/4K/杜比）；不因为 FVP 迁移擅自降档。
- 自动模式保持接口返回顺序，只在进入播放器前剔除 A14 无法硬解的 AV1。
- 直播缓冲窗口限制在 0.5-4 秒，`demuxer.live_eos_timeout` 为 10 秒，
  给移动网络短暂断流恢复时间。
- 直播网络读取错误会映射为 `networkError`，由共享会话做有界重连。

## 播放器控制与诊断

- 播放器左侧亮度手势调用 iOS `UIScreen.main.brightness`，是系统亮度，不是
  Flutter 黑色遮罩；离开播放器不会把系统亮度强行改回。
- 播放器音量滑块、手势和快捷键调用 iOS 系统输出音量（MPVolumeView），
  MDK 播放器自身保持中性音量，避免应用内音量与系统音量叠加。
- “实时播放信息”会显示当前视频和音频 CDN 主机，以及实际解码器、尺寸、码率、
  帧率、缓冲和音画同步；FVP 未上报的字段保留明确占位。
- 播放信息里的 CDN/直播线路可以临时切换；只影响当前播放会话，不改默认
  CDN 优先级。直播线路显示主线、备线1、备线2……。
- 视频或直播实际播放/缓冲期间保持屏幕常亮；暂停、结束或仅听音频时释放。

## 构建

需要 macOS、Xcode、CocoaPods，以及 `.flutter-version` 固定的 Flutter
revision。`pubspec.yaml` 要求 Flutter >= 3.50、Dart >= 3.14。

GitHub Actions 构建说明见 [docs/github-actions.md](docs/github-actions.md)。

```bash
cd ipad
python tool/check-ipad-port.py
flutter pub get
cd ios
MDK_BASE_URL='https://ghfast.top/https://github.com/wang-bin/mdk-sdk/releases/download/v0.39.0' pod install
cd ..
flutter analyze
flutter build ios --release --no-codesign
```

国内网络可换用其他 GitHub 加速镜像；`mdk.podspec` 会校验 Apple SDK 的
SHA-256。详细移植清单、接口变更点和实机测试矩阵见
[iPad FVP 说明](docs/ipad-fvp.md)。

## 已移除/不构建

- Android、Windows、Linux、macOS 平台目录和工作流。
- media_kit 及其原生库插件、Windows 媒体通知通道。
- macOS 多窗口/独立播放窗启动入口和 release smoke。
- Android 公共下载存储、Linux 界面缩放等桌面路径。

`bili_api`、`bili_player`、`bili_danmaku`、`bili_mux` 仍保留，因为登录、
播放契约、弹幕和离线封装需要它们。

## 许可

应用代码沿用上游仓库状态。fvp 为 BSD-3-Clause，MDK 使用其自带 SDK 许可，
FFmpeg/libass 等子依赖保留各自许可。来源、固定提交与哈希见
[第三方说明](THIRD_PARTY_NOTICES.md) 和
[native/fvp/NOTICE.md](native/fvp/NOTICE.md)。
