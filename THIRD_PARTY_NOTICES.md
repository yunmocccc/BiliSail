# 第三方来源与许可

本仓库是个人 iPad 构建，不分发 Android、Windows、Linux 或 macOS 二进制。
Flutter/Dart 依赖的许可证由 Flutter 的 `LicenseRegistry` 和包内原始
`LICENSE` 文件收集；以下仅列出随原生播放路径分发的关键组件。

## fvp

- 版权：Wang Bin
- 许可：BSD-3-Clause
- 源码：https://github.com/wang-bin/fvp/tree/e81637411c58a9ae28de246ee73ad06e3418f10e
- 本仓库只保留 `darwin`、`ios` 和 `lib`。
- 原始许可：`native/fvp/LICENSE-fvp.txt`

Markdown 的 Metal 纹理补丁位于 `native/fvp/apple/metal_texture.inc`，只在
CocoaPods 构建副本中替换 `FvpPlugin.mm` 的 `MetalTexture`；上游源码、
版权头和 BSD 许可保留。

## MDK SDK

- 版权：Wang Bin
- 版本：0.39.0 Apple archive
- 下载：https://github.com/wang-bin/mdk-sdk/releases/tag/v0.39.0
- SHA-256：`1f6ec282787a9dbbcd7b4a2b8ca649c43605f35524ad8d83e8df5c2a670b855e`
- 固定资产：`native/fvp/assets.lock.json`
- 许可文本：`native/fvp/mdk.podspec`

fvp 通过其 Flutter 集成安装上游提供的 Flutter key。MDK 的 SDK 许可独立于
fvp 的 BSD 许可。本构建不下载 Windows/Android/Linux 归档。

## FFmpeg / libass

Apple SDK 内含的 FFmpeg、libass 等库保留各自许可。fvp 的 BSD 许可不覆盖
这些子依赖。

- libass：ISC，https://github.com/libass/libass/blob/master/COPYING
- LGPL 2.1 文本：`packages/bili_mux/LICENSE-FFmpeg.txt`

`bili_mux` 仅用于本地 MP4/MKV 流复制，不参与网络播放或解码。

## MDK C 头文件与音频观察器

`packages/bili_player/third_party/mdk/` 保存 MDK 0.39 的公开 C API 头文件，
仅用于编译音频活动观察器。头文件来源、哈希和用途见
`packages/bili_player/third_party/mdk/SOURCE.md`。该 helper 不持有 MDK
runtime，不读取 PCM、URL 或账号数据。

## 应用与内容

BiliSail 是哔哩哔哩第三方客户端，视频、直播、课程、弹幕和封面来自哔哩哔哩，
与官方无隶属关系。应用代码沿用上游仓库的许可状态；Bilibili 名称、图标和
内容权利归其权利人所有。

项目未声明新的开源许可证。对外分发前需自行核实所有依赖、字体、图标和品牌
资源的使用范围。
