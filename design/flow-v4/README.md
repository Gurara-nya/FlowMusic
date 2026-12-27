# 流光音乐 1.4 · 浮动播放与导航

## 为什么要把底栏放回内容上方

旧布局让列表在播放条上沿结束。哪怕降低色板的透明度，实际可折射的也只有空白页面。新的 `FloatingControls` 让滚动区域延伸到窗口底边，底部导航和迷你播放条在其上绘制。两条浮栏使用同一份高度和安全区数据。它们覆盖的空间作为列表末端的留白，不会挤小可见区域。键盘和遥控器聚焦的项目也会滚入可操作区域。

这个选择参考了苹果将 Music 的 MiniPlayer 作为底部导航附属控件的做法。为保留双时间读数和横向拖动，流光仍采用两行播放条，滚动时不收起进度轨道。[Apple 的标签栏指南](https://developer.apple.com/design/human-interface-guidelines/tab-bars) · [iPhone 音乐播放器](https://support.apple.com/guide/iphone/play-music-iph0138fb328/ios)

## 颜色和材质

- 控件下方的滚动边缘统一柔化，系统按键区域加深遮罩。按钮和小字在玻璃之后绘制，始终保持原始分辨率。
- `LiquidGlassStyle.floatingBar` 用于导航和播放条。它读取已经模糊的局部背景颜色，对过亮或过暗的区域提高染色覆盖度。同一块玻璃两端可以同时保留不同的封面色。未启用自定义滤镜的后端使用保守的半透明磨砂，实色模式跳过折射和模糊。
- 按下播放条时，光点停在指腹下方，松手后扩散消退。首页主卡片只在封面附近加入染色，背景保持克制。

材质与阅读层级参考 [Apple 材质指南](https://developer.apple.com/design/human-interface-guidelines/materials)、[Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219/) 和 [Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356/)。主要播放键通过独立轮廓突出，参考了 [Google 对 Material 3 Expressive 的交互研究](https://design.google/library/expressive-material-design-google-research)。

## 操作规则

| 操作 | 反馈 |
| --- | --- |
| 按住并横拖导航条 | 抬起当前透镜，跟随手指、放大标签、经过相邻目标时给予触感，边缘提供阻力。松手后只确认一次 |
| 在设置的选项条上竖滑 | 交给列表滚动，取消正在预览的选择 |
| 上拉或下拉播放页 | 封面、歌名、控制键与同一根进度轨道沿各自路径移动，松手时带入手势速度。系统取消时回到原目标 |
| 连续点几次不同标签 | 各页从当前位移与速度改向。透明度使用连续的非线性映射，快速切换时保留可见内容 |
| 收起后再次打开 | 队列与歌词保留滚动状态，隐藏的面板停止动画计时，重新显示时歌词继续跟随播放时钟 |
| 随机与循环 | 播放控制左侧切换随机，右侧切换单曲和列表循环。关闭随机恢复原来的循环方式 |
| 打开大字号 | 先保留标题和控制区。空间不足时音质按钮显示短标，完整名称可通过菜单和无障碍标签取得 |

首页、播放器、主题和搜索选择条都使用项目内的 Prism `FloatingNavigationBar`。方向反转保留移动速度，按下反馈与释放使用不同的响应时间。设计参考 [Animate with springs](https://developer.apple.com/videos/play/wwdc2023/10158/) 和 [Motion 的物理弹簧说明](https://motion.dev/docs/react-transitions)。具体参数来自本项目的手势测试与画面复查。

## 回归验证

在项目根目录运行下列检查。组件测试中的部分光学用例只在支持相应着色器的引擎里执行。

```powershell
flutter analyze --no-pub
flutter test --no-pub --reporter expanded test
flutter test --no-pub --reporter expanded packages/prism_ui/test
```

`test/liquid_controls_test.dart` 覆盖透镜的运动、反向、取消、焦点、下层命中、阅读间距和队列位置保留。`test/flight_geometry_test.dart` 在不同尺寸、字号、错误提示和面板状态下检查展开轨迹。`test/progress_paint_test.dart` 直接核对进度轨道的像素、点击位置与语义读数。
