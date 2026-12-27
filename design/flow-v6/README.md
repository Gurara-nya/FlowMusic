# 流光音乐 1.6 · 首次打开、高刷新率和圆角

## 播放条轮廓

默认高度 80 dp，外圆角 28 dp。44 dp 的封面从上、左各内缩 10 dp，内圆角为 18 dp。切换为磨砂或实色时沿用这个轮廓。字体放大后，根据标题行实际高度求封面内边距，同时更新右侧按钮留白。列表内的小封面仍为 10 dp 圆角。

| 位置 | 计算与约束 |
| --- | --- |
| [FlowGeometry 与 FlowRadius](../../lib/ui/flow_geometry.dart) | 页面边距、圆角、缩略图和底栏宽度 |
| [DockLayout 与 PlayerFlight](../../lib/features/player/player_layout.dart) | 令封面的左上圆角中心与底栏重合，展开时按同一条轨迹过渡至大封面或歌词页小封面 |
| [玻璃与触摸](../../lib/features/player/player_glass.dart) | 单一触点弹簧带动底板、封面、标题、按键和时间轴。光斑仍跟随手指 |
| [封面](../../lib/features/player/player_controls.dart) | 阴影和裁切共用当前圆角。播放、暂停仍会改变封面和主按键的形态 |

## 动画与刷新率

[展开手势](../../lib/ui/motion/expanding_surface.dart)在中间行程直接跟随手指。两端各 5.2% 的范围内，用三次曲线把遮罩的速度平滑降到零。[弹簧时钟](../../lib/ui/motion/spring.dart)使用实际帧间隔。主弹簧刚度 49、阻尼比 0.785。通过目标位置时，把同一时刻的速度交给短促的临界阻尼弹簧。系统取消手势时单独回到起点。

[安卓显示策略](../../android/app/src/main/kotlin/com/gurara/flowmusic/PlaybackDisplay.kt)在前台读取当前屏幕支持的同分辨率模式。窗口和 Flutter 的 SurfaceView 向系统请求最高可用刷新率，兼容小数刷新率。进入省电模式、退到后台和销毁窗口时释放请求。Android 最终选择节奏，实际显示还受设备、负载和温度影响。参考 [Android 帧率 API](https://developer.android.com/media/optimize/performance/frame-rate)。

## 首帧和资源

1. [入口](../../lib/main.dart)在读取偏好时加载图形资源，启动界面后并行连接系统播放服务。服务在绑定时读取当前播放状态。无窗口的媒体键启动不依赖首帧。
2. [首页](../../lib/features/home/home_page.dart)把歌曲、歌单和榜单分开处理。歌单占位、失败提示和真实卡片共享同一套宽高。只有主动下拉刷新时才等待全部请求结束。
3. [封面来源](../../lib/design_system/cover_source.dart)合并并发下载。系统媒体控件直接复用常规 JPEG 和 PNG，特殊格式或较大图片在独立任务里转换。[本地系统封面](../../lib/core/player/system_artwork.dart)先写临时文件，完成后原子改名。无需把屏幕上正在绘制的封面读回再编码。
4. [逐字绘制](../../lib/features/player/lyric_ink.dart)为正在唱和淡出的行保留光晕与长音光斑。字面使用缓存的排版，在每个时刻的实际位置绘制。清晰的邻行底图由[歌词景深](../../lib/features/player/lyric_depth.dart)按滚动距离和触摸强度处理。无法加载着色器时使用原生高斯模糊，超长歌词仍可走直接绘制路径。

## 验证

从项目根目录运行 [README 中的命令](../../README.md)。[轮廓测试](../../test/dock_contour_test.dart)检查按压、松手和字体变化。[节奏测试](../../test/cadence_and_geometry_test.dart)在 60、90、120、144 Hz 下检查反向、到达时刻和回弹幅度。帧率实测使用独立的发布模式应用与本地静音样本。比较时分别记录全新安装和保留缓存的进程重启，并同时核对 Flutter 提交和 Android SurfaceFlinger 呈现。不可把虚拟显示模式等同于实体屏幕实测。
