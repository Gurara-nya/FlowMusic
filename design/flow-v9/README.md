# 1.9 · 喜马拉雅纯 Dart 原生直连与统一播放器

[下载正式版](https://github.com/Gurara-nya/FlowMusic/releases/latest) · [1.8 说明](../flow-v8/README.md) · [软件更新](../flow-v7/README.md) · [项目主页](../../README.md)

## 架构概述

喜马拉雅现已彻底脱离 `flutter_inappwebview` / Edge WebView2 网页层，通过纯 Dart 实现的 [XimalayaClient](../../lib/core/providers/ximalaya_client.dart) 与 [XimalayaCrypto](../../lib/core/providers/ximalaya_crypto.dart) 直连线上接口，并与网易云音乐 **100% 共用同一套推荐、探索、音乐库、详情页与 `PlaybackSurface` 原生播放器**。

- **纯 Dart 签名与音源流解密**：内置服务器时钟校准、`xm-sign` 动态签名、`mobile-playpage` AES-128-ECB 与 `mpay` 种子表/RC4 音源流解密，直出 `.m4a` / `.mp3` 交由原生 `audioplayers` 解码，Windows 便携包不再依赖系统 WebView2 运行时。
- **原生双标签登录与双向订阅**：在 `prism_ui` 光学弹窗内提供「扫码登录 + Cookie 登录」；已登录时详情页星标收藏可双向同步喜马拉雅云端「我的订阅」，并自动无损迁移 `1.8` 旧版本机收藏记录。
- **按源隔离音乐库与全局单一队列**：顶部切换「网易云 | 喜马拉雅」仅切换浏览栈与按源隔离的个人音乐库（账号、红心喜欢、最近记录、收藏与订阅互不串台），不打断底部正在播放的音频，支持跨平台入队。
- **大体量有声书选集与多端断点续播**：[CollectionDetailPage](../../lib/features/detail/collection_detail_page.dart) 为有声专辑提供「正序 / 倒序」、分段选集胶囊、触底自动续载与跨页连播；[ListeningProgressNotifier](../../lib/core/player/listening_progress.dart) 自动保存本机单集/专辑进度，并在已登录时与喜马拉雅云端历史收听进度双向同步。
- **统一播放页有声自适应**：在 [PlaybackSurface](../../lib/features/player/now_playing_page.dart) 中播放喜马拉雅节目时，两侧按键自动切换为 `−15s / +15s`，音质胶囊扩展为清晰度与 `0.75x ~ 2.0x` 倍速菜单，第二面板展示纯文本节目简介；遇到无权限的 VIP/付费锁定分集立即暂停并轻量提示，绝不连续跳集。
