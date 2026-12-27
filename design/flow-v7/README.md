# 1.7 · 两个来源与一套导航

[安装包](https://github.com/Gurara-nya/FlowMusic/releases/latest) · [返回项目](../../README.md)

![平板推荐，含双来源切换、垂直导航和悬浮播放条](tablet.png)

图中曲目和封面为本地演示数据。界面来自 Android 模拟器上的 Flutter Release 测试构建。正式安装包不含演示数据。

## 日常操作

| 入口 | 操作 |
| --- | --- |
| 推荐、探索、音乐库 | 轻点或横拖左上角的来源开关。每一边各自保留页面、搜索和滚动位置。 |
| 平板与桌面 | 点击左上角的侧栏按钮切换宽窄布局。按住并竖向拖动可预览目标，松手选择。短窗口下仍能滚到最后一个入口。 |
| 搜索与刷新 | 右上角放大镜打开搜索。刷新作用于当前页面。歌单与专辑中搜索本页曲目，播放页刷新歌词与评论，设置页检查软件版本。 |
| 网易云 | 歌单和专辑封面右下角星标为本机收藏。长按或右击单曲可以调整队列，当前歌曲的时间和暂停状态不变。 |
| 喜马拉雅 | 选择扫码登录、我的订阅或一个分类。搜索先过滤本机收藏和浏览记录，确认提交才打开官网结果。点公开专辑或单集页面上方的爱心可收藏。 |
| 网页播放器 | 向下箭头收起当前网页，底栏可原样展开。关闭网页结束本次网页播放。打开网页会暂停音乐，开始网易云播放会释放网页播放器。 |
| 更新 | 进入设置底部的「软件更新」。关闭启动检查后，手动检查仍然可用。 |

## 喜马拉雅账号与播放

- Windows 使用独立的 WebView2 用户目录，Android 使用本应用的系统 WebView。两个平台的登录状态分别由本地网页运行时管理。Windows 也可以运行 `flowmusic.exe --ximalaya-login` 直接打开登录窗口。
- 确认网址为 [passport.ximalaya.com](https://passport.ximalaya.com/page/web/login) 再用喜马拉雅 App 扫码，在手机上核对并确认。验证码、二维码和会员校验都由官网处理。若二维码过期，刷新当前网页即可。要退出账号，请在官网内执行退出登录。
- 登录使用电脑版入口，完成后的目标页为[我的订阅](https://www.ximalaya.com/my/subscribed)。手机浏览普通内容时，可在地址旁切换手机版或电脑版。切换会重新加载当前页面，可能中断播放。部分移动页面会跳回首页或提示使用喜马拉雅 App。
- 收藏和最近浏览只记录公开页面的类型、数字编号、展示标题与收藏标记。专辑和单集独立计数。普通浏览记录最多 40 条，清空浏览记录保留收藏。打开页面不会被记成已收听。
- 本版本使用官方网页播放器。可播范围、会员、订阅、播放进度、后台行为和设备支持由网站与系统决定。没有申请开放平台的原生播放授权，也未实现跨平台原生账号同步。网页组件禁用脚本桥，应用不读取喜马拉雅凭证，不解析音频地址。
- 如果以后接入原生播放器，需先在[喜马拉雅开放平台](https://open.ximalaya.com/)确认应用审核、用户授权、内容范围、播放 SDK 和 Windows 支持。获批后再依据平台合同实现账号授权与专辑、单集、断点和系统控件的映射。

## 布局与交互实现

- [FlowShell](../../lib/app/shell.dart) 的来源页各自拥有导航栈。歌单详情沿用原有路由与封面过渡。页面切换时保留位置和速度，播放条单独管理。
- [侧栏](../../lib/app/flow_navigation_rail.dart) 使用与底栏共用的 Prism 导航组件。紧凑和展开时宽度分别为 84 与 180 个逻辑像素。字体较大时行距随之增加。
- [SpokenLayer](../../lib/features/spoken/spoken_layer.dart) 第一次打开网页时才创建原生视图。网页出现时移除音乐播放条的浮层，防止其留在登录页上方。右侧弹层和触摸菜单也会覆盖底栏。
- [PlaybackTimeline](../../lib/core/player/playback_timeline.dart) 驱动播放时间与歌词。缩小、展开和拖动使用同一份播放状态。播放条圆角按外轮廓减实际内边距计算。高刷新率由 Android 根据显示模式、省电和前台状态决定。
- [致谢与许可](../../NOTICE) 记录了 FlClash、prism_ui、PaperBase、audio_service 和网页组件的来源。

## Android 7 上的更新连接

1.7.1 补充了部分 Android 7 系统信任库缺少的 ISRG Root X1。只在 API 24 和 25 上由更新模块将公开证书加入独立的 TLS 上下文。保留系统信任链、域名、有效期和签名验证，不改设备设置。音乐请求与网页登录仍使用原有连接。

证书取自 [Let’s Encrypt 的 ISRG Root X1](https://letsencrypt.org/certs/isrgrootx1.pem)，与 Mozilla 信任库中的 DER 数据逐字节核对。摘要见 [更新连接测试](../../test/update_transport_test.dart)。证书变更或过期时应按公开证书源重新核对，不应跳过 TLS 校验。

在隔离的 Android 7.0 模拟器中，使用较低构建号的内部客户端验证了检查更新、下载 GitHub Release、核对文件、打开系统安装确认以及覆盖安装。系统中的安装文件与公开包 SHA-256 完全一致。未安装此修复的旧版若无法连接 GitHub，需要从发布页手动下载一次新版。

## 发布和验证

检查稳定版使用公开的 [GitHub Releases](https://github.com/Gurara-nya/FlowMusic/releases)。首帧完成后至少等待 3 秒再检查，每 12 小时最多提醒一次，可关闭。请求超时、接口限流或丢失资产摘要时尝试同仓库的版本清单。检查过程不会自动下载安装包。

维护者先更新 `pubspec.yaml` 中的正式版本和递增构建号，再从项目根目录执行以下命令。

```powershell
flutter pub get
flutter analyze
flutter test --reporter expanded
flutter test --reporter expanded packages/prism_ui/test
flutter test --enable-impeller --reporter expanded test packages/prism_ui/test/widgets/liquid_glass_host_test.dart
flutter build apk --release
flutter build windows --release
```

将 APK 与包含整个 Release 目录内容的 ZIP 放入独立输出目录。ZIP 的根目录需要有 `flowmusic.exe`。例如 1.7.1+13 使用以下命名。

```text
FlowMusic-1.7.1-13-Android.apk
FlowMusic-1.7.1-13-Windows-x64.zip
```

准备 UTF-8 更新说明文件，然后生成与客户端解析格式相同的版本清单，再生成校验值。

```powershell
dart run tool/release_manifest.dart dist release-notes.md
Get-ChildItem -LiteralPath dist -File |
  Where-Object Extension -In '.apk','.zip' |
  ForEach-Object { "$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.Name)" } |
  Set-Content -LiteralPath dist/SHA256.txt -Encoding ascii
```

在同名版本标签（如 `v1.7.1`）的正式 Release 中一起上传两个包、`FlowMusic-update.json` 和 `SHA256.txt`。再次下载核对文件长度和 SHA-256。更新检查依赖 GitHub 与仓库权限的安全性。

Android 会额外检查包名、签名和构建号，交由系统界面确认安装。为了让旧测试版可覆盖升级，本次使用原有本机调试证书签署 Release APK。私钥不在仓库内。Windows 便携版先在临时目录校验和解压，再由已安装应用附带的脚本替换程序文件。文件被占用时尝试回滚并重启。
