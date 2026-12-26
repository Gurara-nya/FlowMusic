# 流光音乐 · FlowMusic

面向 **Android**、**Windows** 与 **macOS** 的跨平台流光音乐客户端（基于 Flutter 构建）。

## 核心特性（Phase 1 — 网易云音乐全链路验证）

- **流光视觉与液态毛玻璃设计系统**
  - **GPU 流光动态背景（`shaders/artwork_flow.frag`）**：基于专辑封面环形色相均值取色（Circular HSB Mean）与高斯柔化纹理，多层反向慢旋 + 6 频段柔和透镜形变 + 峰值压限与屏幕空间抗色带抖动，确保歌词与控件清晰通透。
  - **液态毛玻璃控件（`GlassSurface`）**：高斯背景模糊、方向性高光描边、指尖/指针跟随聚光以及按压弹性体积形变回弹。
- **Android 优先响应式双态交互 + Windows 桌面自适应**
  - **Android 竖屏**：悬浮胶囊液态玻璃底栏（推荐 · 探索 · 音乐库 · 设置）+ 悬浮迷你播放条，点击或上滑平滑展开全屏流光正在播放页。
  - **Android 横屏**：资料库/歌单/专辑自动支持带镜面地板倒影与刻度触感反馈的 **3D 封面流（Cover Flow）**；正在播放页自动切换为**左封面控制 + 右同步歌词**双栏布局。
  - **Windows / 宽屏桌面（`>= 780dp`）**：自动切换为左侧毛玻璃导航侧边栏 + 主内容画布 + 底部悬浮胶囊播放控制栏 + 全屏双栏流光歌词页。
- **纯 Dart 网易云音乐直连引擎（支持可选自定义 API 兜底）**
  - 原生内置 `Weapi`（AES-128-CBC + RSA）与 `Eapi`（MD5 + AES-128-ECB）纯 Dart 加密直连，免部署 Node 后端，单安装包开箱即用；同时支持在「设置」中配置自建 `NeteaseCloudMusicApi` 地址兜底。
  - 支持扫码登录 / Cookie 登录、热门与每日推荐歌单、排行榜、单曲/歌单/专辑搜索、歌单与专辑详情、多档音质（标准 / 极高 / 无损 / Hi-Res）流式播放与自动降级。
  - **多源逐字歌词系统**：支持网易云 `yrc` 逐字歌词、`lrc` 逐行歌词、中文翻译 `tlyric`、日语罗马音 `romalrc`，并自动查询 **AMLL TTML 逐字歌词库**优选校对歌词，搭配热门评论浏览。

## 开发与构建

```powershell
# 获取依赖
flutter pub get

# 运行（Android 设备/模拟器 或 Windows 桌面）
flutter run -d android
flutter run -d windows

# 构建发布包
flutter build apk --release
flutter build windows --release
```
