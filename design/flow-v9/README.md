# 1.9 · 喜马拉雅纯 Dart 原生直连、灵动 Q 弹动效与统一播放器

[下载正式版](https://github.com/Gurara-nya/FlowMusic/releases/latest) · [1.8 说明](../flow-v8/README.md) · [软件更新](../flow-v7/README.md) · [项目主页](../../README.md)

## 架构概述（1.9.0 – 1.9.1）

喜马拉雅现已彻底脱离 `flutter_inappwebview` / Edge WebView2 网页层，通过纯 Dart 实现的 [XimalayaClient](../../lib/core/providers/ximalaya_client.dart) 与 [XimalayaCrypto](../../lib/core/providers/ximalaya_crypto.dart) 直连线上接口，并与网易云音乐 **100% 共用同一套推荐、探索、音乐库、详情页、主播主页与 `PlaybackSurface` 原生播放器**。

- **四级音源流解密与抗风控兜底**：内置服务器时钟校准与 `xm-sign` 动态签名，串联 `mobile-playpage/track/v3` AES-128-ECB 解密、`mpay` 种子表/RC4 VIP 已购令牌解密、`mobile/v1/track/ca/playpage` 非标 ESI 清洗直连与自定义兜底 API，直出 `.m4a` / `.mp3` 交由原生 `audioplayers` 解码，Windows 便携包不再依赖系统 WebView2 运行时。
- **全量内容解析与原生主播主页**：支持 20 大官方一级分类与「综合 / 最新 / 最热」排序、首页「热播榜 / 飙升榜 / 新品榜 / 免费榜」四榜单实时切换、`search.ximalaya.com/suggest` 搜索实时联想与专辑直达、「专辑 / 声音 / 主播」三栏搜索，以及聚合主播资料、代表作专辑与最新声音的 [AnchorDetailPage](../../lib/features/detail/anchor_detail_page.dart)；封面统一升级至 `imagev2.xmcdn.com` 512px/256px CDN 裁剪加速。
- **单集完整简介、文稿、章节定位与二级热评**：通过 `/revision/track/simple` 独立解析单集完整 `richIntro` 与创作者文字文稿（`draft`），自动识别节目时间轴（如 `[01:30]`）生成可点击跳转胶囊及一键「跳过片头」，热评面板支持二级神评回复弹簧折叠展开。
- **灵动 Q 弹物理曲线与零卡帧合成优化**：重调校全局欠阻尼弹簧组（`Springs.layout`、`Springs.lively`、`Springs.page`、`CollectionRoute`），为图标状态切换、`±15s` 速度累加旋转脉冲、胶囊选中果冻微弹与播放器收放回弹注入灵动反馈；`ArtworkRoute` 升级为硬件加速 `ClipRSuperellipse` 解析裁剪与独立 `RepaintBoundary`，配合 `PageStage` 离场 GPU 快照实现高刷零掉帧。
- **原生睡眠定时、双向订阅与多端断点续播**：顶栏音质胶囊内置睡眠定时（`播完当前暂停` 及 `15/30/45/60 分钟`）；[CollectionDetailPage](../../lib/features/detail/collection_detail_page.dart) 提供正倒序、分段选集、跨页连播与单节点连续展开长简介；已登录时双向同步喜马拉雅「我的订阅」与云端历史收听进度。
