# 流光音乐 · FlowMusic

流光音乐是一个基于 Flutter 与 [prism_ui](https://github.com/chen08209/prism_ui) 的非官方客户端。采用**「首页 / 网易云 / 喜马拉雅 / 设置」**四一级导航架构：启动即同步双平台云端与本机最近播放并在首页直接呈现（静默恢复上次收听曲目与精确毫秒断点至底栏）、首页支持网易云 + 喜马拉雅双端综合搜索，底栏与手机竖屏封面直接内嵌实时滚动歌词；后台均通过纯 Dart 加密引擎直连并共用同一个原生播放器（网易云支持逐字歌词与红心双向同步，喜马拉雅支持倍速、`±15s`、多分集正倒序选集、纯文本节目简介与跨端断点续播）。

[下载最新版](https://github.com/Gurara-nya/FlowMusic/releases/latest) · [Android 通用 APK](https://github.com/Gurara-nya/FlowMusic/releases/download/v1.11.0/FlowMusic-1.11.0-18-Android.apk) · [Windows x64 便携包](https://github.com/Gurara-nya/FlowMusic/releases/download/v1.11.0/FlowMusic-1.11.0-18-Windows-x64.zip) · [文件校验值](https://github.com/Gurara-nya/FlowMusic/releases/download/v1.11.0/SHA256.txt)

<p align="center"><img src="design/flow-v7/home.png" width="30%" alt="推荐与播放条"> <img src="design/flow-v7/lyrics.png" width="30%" alt="逐字歌词"> <img src="design/flow-v7/spoken.png" width="30%" alt="喜马拉雅入口"></p>

上图使用本地演示曲目和封面。正式包不含这些示例、录音或登录信息。

## 安装和使用

- Android 7.0 及以上安装 APK。部分 Android 7 设备的系统证书库缺少 GitHub 所需的信任根。如果旧版检查更新失败，请从发布页下载一次 **1.7.1** 或更高版本的 APK 覆盖安装。本次沿用早期版本的本地调试签名以支持原机覆盖安装。APK 使用 Release 模式构建。自行编译的签名可能不同。
- Windows x64 解压到可写目录，启动 `flowmusic.exe`，保留同目录的 DLL 与 data 文件夹（已彻底移除 WebView2 运行时依赖）。
- 点右上角放大镜搜索，点旁边的刷新按钮重载当前页。歌单和专辑封面上的星标会将其收藏到本机。长按歌曲或单击鼠标右键可选下一首播放、入队、喜欢和复制歌名。
- 喜马拉雅登录请切到「喜马拉雅 → 音乐库 → 登录」（或在「设置 → 账号与音源」），支持与网易云同款的**原生扫码登录**与 **Cookie 登录**。登录后自动拉取并双向同步「我的订阅」与云端历史收听进度；专辑详情页支持正序/倒序、分段选集与一键「继续播放」，播放页自适应切换为 `±15s` 快退/快进、`0.75x~2.0x` 有声倍速与纯文本单集简介面板。
- 在「设置 → 软件更新」手动检查 GitHub 正式版。可关闭启动检查，或忽略指定版本。自动检查只做提醒。下载完成后会校验文件大小和 SHA-256，安装由你确认。
- 项目包含 macOS 源码。本次提供 Android 和 Windows 包。

[1.9 喜马拉雅纯 Dart 原生直连与统一播放器](design/flow-v9/README.md) · [1.8 喜马拉雅原生浏览和播放控制](design/flow-v8/README.md) · [1.7 双来源、导航与软件更新](design/flow-v7/README.md) · [1.7 平板布局](design/flow-v7/tablet.png)

[1.6 首次打开、高刷新率和圆角](design/flow-v6/README.md) · [1.5 播放手势、平板与系统媒体控件](design/flow-v5/README.md) · [1.4 浮动播放条、导航手势和测试说明](design/flow-v4/README.md)

## 核心特性

- **首次打开与高刷新率**
  - 首页分区加载。播放条与导航栏共用玻璃采样，文字和普通图标单独合成。安卓按当前分辨率请求更高刷新率，后台与省电模式下撤销，系统决定实际刷新率。
  - 封面和底栏共用缩放中心。默认上、左边距均为 10 dp，封面圆角由外圆角减去实际边距得到。弹簧按相邻帧的真实时间推进，手势中途反向时保留位置与速度。

- **平板与系统播放控制**
  - 横屏歌单左右分栏，竖屏平板播放器把封面和控制放在歌词上方。歌单、专辑、歌词、评论和队列在顶部可继续下拉返回。播放条的歌名与封面支持横滑切歌。
  - Android 支持通知栏场景化快捷控制（听歌「上一首 / 播放·暂停 / 下一首 / ♥红心喜欢」，听书「快退15s / 播放·暂停 / 快进15s / 下一集」）、点击通知或桌面小组件直达播放页、Android 11+ 系统媒体恢复与车载蓝牙曲库浏览、移动网络切换音源自动重连，以及冷启动保留圆角封面的「流光音乐 · 正在播放」桌面小组件；Windows 支持系统媒体面板与右下角原生通知区域托盘后台常驻。系统、应用和后台复用同一个播放器。

- **封面染色与液态玻璃**
  - 保留本地 `prism_ui` 的折射、色散、按压反馈、粘连、导航透镜，以及清透、磨砂和实色选项。深色播放页在石墨灰底色上呈现轻微流光，保留反向慢旋、六组动态透镜、亮度限制和抗色带抖动。六组变化来自程序动画。
  - `CoverSource` 共享下载内容，`MusicArtwork` 和 Flutter 图像缓存共享解码结果。播放条、播放大图和背景取色使用同一个 512 档封面地址。上一帧保留至替换图解码，过期请求的结果丢弃。GPU 背景在自己的绘制边界内更新。
  - 保留 HCT 全局染色、手动色板、主题风格与 OLED 纯黑模式。
- **页面与播放交互**
  - `FlowShell` 为每个标签保留独立导航栈。`FloatingControls` 把播放条和导航浮在页面上方，真实列表可以从下方滚过。`BottomInsetScope` 把两条浮栏和安全区的高度传给列表，末行和键盘焦点能停在浮栏上方。
  - 首页、播放页、搜索结果、主题与登录方式共用 Prism 的 `FloatingNavigationBar`。按下时抬起透镜，横拖预览，松手确认。取消时回到原选项。竖向滚动交给页面。宽屏把歌词、热评和队列排成较矮的横排。
  - 浮栏玻璃按局部背景亮度调节染色，保留色散和触点高光。支持 Impeller 着色器滤镜的设备使用局部亮度保护，其他渲染后端用更厚的半透明底色。磨砂和实色面板仍可在设置里选择。
  - `LiftedPress` 在原位处理点击和滚动，把按压期间的绘制交给所在路由的浮层。沿用 Prism 的按压弹簧，卡片可在横向、纵向滚动区域外完整放大。松手回弹后，由原列表恢复绘制。
  - `ArtworkRoute` 让封面在列表与详情页之间移动，`NavigationMotion` 让底栏读取同一路由进度。打开、返回和中途取消共用同一套坐标。详情页优先保留入口封面，避免接口返回不同地址时闪成灰块。
  - `ExpandingSurface` 在播放条所在位置保留布局空间，`PlayerFlight` 把手势进度映射到封面、曲名和控制键。轻点、慢拖、回拉取消和系统返回均可接续当前状态。播放器复用 Prism 的分段控件和音质弹层，支持拖动选择及光学透镜反馈。
  - `MotionLayers` 保留不同页面的位移、速度和可见度。离场页面和设置页的短暂缓存与可交互的导航分层，首次进入探索页时数据继续刷新。收起播放器后保留歌词、队列滚动位置和已解码背景，暂停隐藏面板的动画。
  - 随机播放与循环模式放在上一首、播放和下一首的两侧。关闭随机会回到原先的循环方式。播放图标与按钮轮廓由同一个弹簧控制。各列表里的律动条提示播放状态，随进度时钟绘制，不采集声音。
  - `PlayerLayout` 先给进度、播放控制和文字留足空间，再按剩余宽高分配封面。竖屏封面和歌词切换复用封面节点，宽屏歌词、热评和队列沿用同一面板状态。
- **播放进度与手势**
  - 首页播放条和展开的播放页共用 `PlaybackSurface`。封面、歌名、上一首、播放、下一首和进度条在切换时保留原组件。短横屏把导航移到左侧，保留顶部搜索与刷新控件。
  - `PlaybackSession` 隔离每次音源加载。播放时每 180 毫秒向系统读取一次位置，同一时间只允许一个读取请求。定位指令串行执行，旧请求的返回值不能覆盖新的定位。暂停换音质保留进度和暂停状态。
  - `PlaybackTimeline` 让播放条和逐字歌词共用单调时钟。正常播放时在两次采样之间按屏幕刷新率绘制，长时间收不到回报时最多外推 380 毫秒。暂停、切歌和定位会更新基准。
  - `ProgressGeometry` 按可见轨道统一计算绘制与点击位置。横拖预览，松手定位一次，系统取消时回到正在播放的位置。点歌单封面进入详情，点右下角播放按钮直接播放。
- **逐字歌词**
  - `KaraokeLyricsView` 结合虚拟列表、可改向弹簧、按行缓存的字形排版和共享播放时钟。保留逐字扫光、上浮、长音微光、邻行景深与触摸清晰化。支持翻译、罗马音及和声。
  - [播放器布局和手势](design/flow-v5/README.md) 记录了播放页和底栏之间如何衔接。

- **纯 Dart 网易云音乐直连引擎（支持可选自定义 API 兜底）**
  - 原生内置 `Weapi`（AES-128-CBC + RSA）与 `Eapi`（MD5 + AES-128-ECB）纯 Dart 加密直连，免部署 Node 后端，单安装包开箱即用；同时支持在「设置」中配置自建 `NeteaseCloudMusicApi` 地址兜底。
  - 支持扫码登录 / Cookie 登录、热门与每日推荐歌单、排行榜、顶栏水滴变形实时搜索、歌单与专辑详情、多档音质（标准 / 较高 / 极高 / 无损 / Hi-Res）流式播放与自动降级。
  - 支持网易云 `yrc` 逐字歌词、`lrc` 逐行歌词、中文翻译 `tlyric`、日语罗马音 `romalrc` 以及 **AMLL TTML 逐字歌词库**自动优选融合与热门评论浏览。

## 开发、连续性验证与构建

需要 Flutter 3.50 及以上与 Dart 3.14 及以上。Windows 需要 Visual Studio 的桌面 C++ 开发组件和 Windows SDK。首次构建需下载 NuGet 依赖。安卓工程使用 Java 17。

```powershell
# 获取依赖
flutter pub get

# 静态检查与 JumpWatch 逐帧连续性测试
flutter analyze
flutter test --reporter expanded

# 分开检查轨道绘制像素、播放后端乱序、横竖屏轨迹和搜索反向操作
flutter test test/system_playback_test.dart test/collection_gesture_test.dart test/tablet_layout_test.dart
flutter test test/liquid_controls_test.dart test/progress_paint_test.dart test/playback_timeline_test.dart test/flight_geometry_test.dart test/search_motion_test.dart

# 首屏占位、封面共用、刷新率与播放条的圆角轨迹
flutter test test/first_view_test.dart test/first_load_work_test.dart test/startup_test.dart test/cover_source_test.dart
flutter test test/cadence_and_geometry_test.dart test/dock_contour_test.dart test/lyric_ink_test.dart test/lyric_depth_test.dart

# 喜马拉雅纯 Dart 加解密、直连引擎、断点续播与统一界面/播放页验证
flutter test test/ximalaya_crypto_and_client_test.dart test/listening_progress_test.dart test/spoken_player_test.dart test/system_playback_test.dart

# 双来源独立栈、按源隔离音乐库、更新与播放队列
flutter test test/spoken_navigation_test.dart test/spoken_library_test.dart
flutter test test/software_update_test.dart test/update_transport_test.dart test/update_ui_test.dart test/saved_collections_test.dart test/queue_actions_test.dart

# Windows 上的 Android 刷新率单元测试
Push-Location android
.\gradlew.bat :app:testDebugUnitTest
Pop-Location

# 项目内使用的 Prism 控件
flutter test packages/prism_ui/test/widgets/navigation_dock_test.dart packages/prism_ui/test/widgets/segmented_control_test.dart packages/prism_ui/test/widgets/scaffold_repaint_test.dart packages/prism_ui/test/widgets/liquid_glass_host_test.dart packages/prism_ui/test/widgets/liquid_glass_test.dart

# 运行（Android 设备/模拟器 或 Windows 桌面）
flutter run -d android
flutter run -d windows

# 构建发布包
flutter build apk --release
flutter build windows --release
```
