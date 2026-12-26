# 流光音乐 · FlowMusic

面向 **Android**、**Windows** 与 **macOS** 的跨平台光学流光音乐客户端（基于 Flutter + `prism_ui` 光学引擎与连续物理弹簧系统构建，无 `MaterialApp` 依赖）。

## 核心特性

- **光学液态玻璃与 GPU 流光视觉系统**
  - **GPU 流光动态背景（`shaders/artwork_flow.frag`）**：基于专辑封面环形色相均值取色（Circular HSB Mean）与柔化纹理，多层反向慢旋 + 6 频段柔和透镜形变 + 峰值压限与屏幕空间抗色带抖动，与 `PrismApp` 根节点 `LiquidGlassHost` 实时融合。
  - **真折射色散液态玻璃（`packages/prism_ui` · `shaders/liquid_glass.frag` + `shaders/ink_sparkle.frag`）**：默认启用清透透镜玻璃（`GlassLook.clear`），具备超椭圆几何边缘折射、红蓝边缘色散（Chromatic Dispersion）、按压内发光（`uGlow`）、液态粘连按钮组（`GooSurface`）与星尘微光涟漪（`PressSurface`），并可在设置页可拖拽玻璃试玩台中切换「清透玻璃 / 磨砂玻璃 / 实色表面」。
  - **动态封面 HCT 全局染色**：切歌时自动从当前专辑封面提取主色种子，驱动全局 HCT 色彩体系与迷你播放条边缘微光通过 `ThemeCrossFade` 平滑渐变，同时支持手动色板、Vivid/Soft/Mono 风格与 OLED 纯黑深色模式。
- **单树连续响应式壳层与物理弹簧转场（`JumpWatch` 逐帧零跳变验证）**
  - **全局单树 `FlowShell`**：Android 竖屏、Android 横屏与 Windows 宽屏共享同一棵不销毁的组件树，任意拖拽窗口宽度跨越断点或旋转屏幕均零树重建、零滚动位置丢失。
  - **持久折射迷你播放条 + 光学浮起放大镜底栏（`NavigationDock`）**：全局唯一持久 `PersistentMiniPlayerHost`，进入歌单/专辑详情子页面时底栏平滑下沉退场，同一迷你播放条同步顺着 `Springs.size` 下滑贴合底部安全区，永不卸载闪烁；点击迷你播放条或歌单封面通过 `OpenContainerTransition.zoom` 原地超椭圆几何展开，下滑阻尼手势顺滑缩回原位。
  - **连续速度弹簧 3D 封面流（`CoverFlowView`）**：基于 `SpringScalar` + `StepClock` 连续速度物理弹簧与镜面地板倒影，快速连拨持续累积动量，支持移动端横屏自动优雅切入。
- **全屏流光播放页与 120fps 逐字歌词引擎**
  - 发光弹性膨胀进度条、封面左右阻尼滑动切歌、薄光学玻璃音质菜单与连续 `PageStage` 视图切换。
  - **120fps 逐字卡拉 OK 引擎（`KaraokeLyricsView`）**：`SuperSliverList` 视口虚拟化 + `SpringValue` 连续速度保持滚行 + `_KaraokeGlyphPainter` 字形排版缓存 0-rebuild 逐字扫光、上浮与长音微光 + 邻近行光学景深模糊（手指触碰瞬间平滑融化清透）。
- **纯 Dart 网易云音乐直连引擎（支持可选自定义 API 兜底）**
  - 原生内置 `Weapi`（AES-128-CBC + RSA）与 `Eapi`（MD5 + AES-128-ECB）纯 Dart 加密直连，免部署 Node 后端，单安装包开箱即用；同时支持在「设置」中配置自建 `NeteaseCloudMusicApi` 地址兜底。
  - 支持扫码登录 / Cookie 登录、热门与每日推荐歌单、排行榜、顶栏水滴变形实时搜索、歌单与专辑详情、多档音质（标准 / 较高 / 极高 / 无损 / Hi-Res）流式播放与自动降级。
  - 支持网易云 `yrc` 逐字歌词、`lrc` 逐行歌词、中文翻译 `tlyric`、日语罗马音 `romalrc` 以及 **AMLL TTML 逐字歌词库**自动优选融合与热门评论浏览。

## 开发、连续性验证与构建

```powershell
# 获取依赖
flutter pub get

# 静态检查与 JumpWatch 逐帧连续性测试
flutter analyze
flutter test --reporter expanded

# 运行（Android 设备/模拟器 或 Windows 桌面）
flutter run -d android
flutter run -d windows

# 构建发布包
flutter build apk --release
flutter build windows --release
```
