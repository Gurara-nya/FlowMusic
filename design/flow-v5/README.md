# 流光音乐 1.5 · 播放、手势与大屏

## 从播放条到全屏

手机底部保留一个实体播放条。点开、上推、按返回键、下拉和中途反向都沿用这一块表面。封面、曲名、主按键和进度条在原位置之间移动。玻璃由小到大时，底色先覆盖列表，再退掉折射。边缘渐变给系统按键留出对比度，玻璃之外没有横切屏幕的矩形模糊层。全屏流光仍使用封面色、六组缓动形变和原有逐字歌词效果。

`ExpandingSurface` 管理手势和返回栈，`PlayerFlight` 定义轨迹，`PlayerLayout` 分配空间。播放页采用刚度 52、阻尼比 0.81 的弹簧。边缘到达屏幕时停下，封面轻微回弹。松手速度会带入剩余行程，反向操作能接续当前速度。主界面和播放器内的标签复用 Prism 透镜，按住横滑可预览，松手才确认。

- [Apple 关于弹簧动画与中断的说明](https://developer.apple.com/videos/play/wwdc2023/10158/)
- [Apple 的液态玻璃材质说明](https://developer.apple.com/videos/play/wwdc2025/219/)
- [Material 3 Expressive 的交互研究](https://design.google/library/expressive-material-design-google-research)

## 手势

| 位置 | 操作 | 效果 |
| --- | --- | --- |
| 播放条 | 点封面、点歌名或上拉 | 展开播放器 |
| 封面或曲名 | 横向滑动 | 左滑下一首，右滑上一首。中途取消保留当前歌曲 |
| 进度轨道 | 点击或横拖 | 点击定位，拖动时预览时间，松手提交一次 |
| 歌单、专辑和本地歌曲集合 | 到顶后继续下拉 | 页面跟手返回。短拉、反向或系统取消会恢复到详情 |
| 歌词、热评、播放队列 | 到顶后继续下拉 | 收回到播放条 |
| 音质菜单 | 在打开途中关闭 | 从当前形状收回，保留回弹时间 |
| 设置 | 点选顶部材质 | 直接切换通透折射、磨砂雾化和实色面板 |

`PullDownController` 只接管用户在列表顶部继续向下拖动的距离。列表中段由滚动组件处理。滚轮、惯性滑行和程序定位不会触发返回。

1.5.1 中，详情页的标题、工具栏、封面与卡片外缘共享 `_PageFlight`。下拉时先移动完整的页面，待文字和按钮淡出后，封面才离开歌单中的位置，回到首页对应的卡片。反向推过下拉起点时，同一根手指可继续向上滚动。系统中断会撤销这次拖动。

## 平板与分屏

首页歌单和歌曲列使用侧栏、左右内边距扣除后的实际宽度。较宽的歌单详情左侧保留封面、简介与播放操作，右侧单独滚动。空间不足时简介回到列表顶部，歌曲列表仍使用同一个滚动位置。

平板竖屏把唱片和控制键并排放在上方，给歌词或队列保留整行宽度。横屏把播放控制放在左侧，右侧留给三种内容。只要能容纳双栏，重排会先给封面下方腾出位置，再移动控制键，最后展开阅读区。小屏横向模式保留封面流。

[Android 自适应双栏设计](https://developer.android.com/develop/ui/compose/layouts/adaptive/list-detail)

## 系统控制

- Android 使用 Media3 ExoPlayer 作为 `audioplayers` 的后端。锁屏、通知、耳机键和桌面组件共用同一个媒体会话。桌面长按空白处，进入小组件，选择「流光音乐 · 正在播放」。较窄时收起部分辅助内容，宽度足够时由系统桌面更新计时。
- Windows 在第一次请求播放时连接原生 SMTC 面板。仅该插件启用 C++20，支持当前 MSVC 的标准协程。macOS 使用 `audio_service` 的 Darwin 实现。
- 应用与后台服务共用 Riverpod 中的 `PlayerController`。加载期间能取消播放，明确的播放和暂停命令可重复发送。短暂音频中断结束后，只恢复仍然有效的播放请求。拔掉耳机、手动暂停和停止之后都不会自动播放。
- 暂停时释放音频焦点和播放服务的 CPU 唤醒锁。Android 暂停后保留可继续播放的前台通知，连续暂停十分钟、手动停止或在暂停时移除任务会结束会话。正在播放时移除任务可继续听歌。
- 系统只拿到媒体信息和本地缩略图。大歌单向系统提供当前曲目附近最多 81 首，应用内队列保留完整列表。缩略图复用 Flutter 图像缓存，临时目录保留最近 12 张。桌面小组件只接收本应用会话，不需要读取其他应用的通知。
- [Android 媒体控件](https://developer.android.com/media/implement/surfaces/mobile) · [后台播放](https://developer.android.com/media/media3/session/background-playback) · [Windows SMTC](https://learn.microsoft.com/en-us/windows/uwp/audio-video-camera/system-media-transport-controls) · [本地 audio_service 变更说明](../../packages/audio_service/FLOWMUSIC.md)

## 复测

```powershell
flutter pub get
flutter analyze
flutter test --reporter expanded
flutter test packages/prism_ui/test --reporter expanded
```

- 通过 `flutter test tool/render_launchers.dart` 可以从同一份矢量绘制代码导出启动图标。Android 8 及以上使用前后景独立的自适应图标，Android 13 及以上还提供单色图层。
- `test/system_playback_test.dart` 检查指令、封面乱序、音频中断和长队列映射。
- `test/collection_gesture_test.dart` 检查顶部手势、反向拖动和取消。
- `test/tablet_layout_test.dart` 检查大屏、分屏比例和方向切换时各控件的边界。
- `test/flight_geometry_test.dart` 和 `test/liquid_controls_test.dart` 按帧检查封面、控制键、时间刻度与玻璃的过渡。
