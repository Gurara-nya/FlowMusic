import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/messages.dart';
import '../../core/models/music_models.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';
import '../../widgets/plate.dart';
import '../library/login_sheet.dart';

const _styleNames = {
  ColorStyle.vivid: '鲜明',
  ColorStyle.tinted: '染色',
  ColorStyle.soft: '柔和',
  ColorStyle.monochrome: '黑白',
};

/// Settings & Optical Playground Page modeled directly on PaperBase's `ToolsPage`
/// & `ThemePage`:
/// - Live draggable LiquidGlass Refraction Stage ("拖一拖这块板子")
/// - Clear / Frosted / Opaque glass mode switcher
/// - Dynamic Cover HCT Theme Tinting + Manual Seed Swatches + OLED Pure Black
/// - Text Scale Spring Slider
/// - NetEase Account & Custom NeteaseCloudMusicApi Fallback Dialog
/// - Preferred Audio Quality & AMLL TTML Lyrics options
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final bottomInset = BottomInsetScope.of(context) + 28.0;
    final scale =
        settings.textScale ??
        MediaQuery.textScalerOf(context).scale(1).clamp(0.85, 1.35);

    return Scaffold(
      title: '设置',
      body: SectionsView(
        bottom: bottomInset,
        children: [
          // 1. Optical LiquidGlass Playground & Mode
          generateSection(
            title: '光学液态玻璃',
            items: [
              const SectionRow(
                padding: EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: _OpticalGlassStage(),
              ),
              for (final look in GlassLook.values)
                Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: look == settings.glassLook,
                  child: DecorationListItem(
                    leading: ExcludeSemantics(child: _GlassLookThumb(look: look)),
                    title: Text(look.label),
                    subtitle: Text(
                      look.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: SpringFade(
                      visible: look == settings.glassLook,
                      scale: 0.3,
                      spring: Springs.lively,
                      child: const SelectionCheck(),
                    ),
                    onPressed: () => notifier.setGlassLook(look),
                  ),
                ),
            ],
          ),

          // 2. Dynamic Cover HCT Color & Appearance
          generateSection(
            title: '流光色彩与明暗',
            items: [
              Choices(
                child: SegmentedControl<ThemeMode>(
                  segments: const [
                    (ThemeMode.system, '跟随系统'),
                    (ThemeMode.light, '浅色'),
                    (ThemeMode.dark, '深色'),
                  ],
                  value: settings.themeMode,
                  onChanged: notifier.setThemeMode,
                ),
              ),
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.pureBlack),
                title: const Text('深色时用纯黑背景'),
                subtitle: const Text('适合 OLED 屏幕'),
                value: settings.pureBlack,
                onChanged: notifier.setPureBlack,
              ),
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.paintbrush),
                title: const Text('随播放封面动态染色'),
                subtitle: const Text(
                  '切歌时全局主题随封面色平滑过渡',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: settings.dynamicCoverTheme,
                onChanged: notifier.setDynamicCoverTheme,
              ),
              SectionRow(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: MotionWrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (final c in flowSeedColors)
                      _SeedSwatch(
                        key: ValueKey(c),
                        color: c,
                        selected: c == settings.seedColor,
                        onPressed: () => notifier.setSeedColor(c),
                      ),
                  ],
                ),
              ),
              Choices(
                child: SegmentedControl<ColorStyle>(
                  segments: [
                    for (final s in ColorStyle.values) (s, _styleNames[s]!),
                  ],
                  value: settings.colorStyle,
                  onChanged: notifier.setColorStyle,
                ),
              ),
            ],
          ),

          // 3. NetEase Account & Custom Fallback API
          generateSection(
            title: '网易云音乐与音源连接',
            items: [
              ListItem(
                leading: const GlyphIcon(MusicGlyphs.user),
                title: Text(
                  settings.accountProfile?.nickname ?? '连接网易云音乐账号',
                ),
                subtitle: Text(
                  settings.isLoggedIn
                      ? '已加密直连 · 点击退出'
                      : '扫码或 Cookie 同步云端歌单',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  if (settings.isLoggedIn) {
                    notifier.logout();
                    showFlowBanner('已退出网易云账号');
                  } else {
                    NeteaseLoginSheet.show(context);
                  }
                },
              ),
              ListItem<String>.input(
                leading: const GlyphIcon(AppGlyphs.sliders),
                title: const Text('自定义兜底 API 地址'),
                subtitle: Text(
                  settings.customApiBaseUrl.isEmpty
                      ? '留空默认纯内置加密直连'
                      : settings.customApiBaseUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                dialogTitle: '自定义兜底 API 地址',
                hintText: '留空即纯内置直连，或填 http://127.0.0.1:3000',
                value: settings.customApiBaseUrl,
                resetValue: '',
                onChanged: (val) {
                  if (val != null) {
                    notifier.setCustomApiBaseUrl(val);
                  }
                },
              ),
              ListItem<AudioQualityLevel>.options(
                leading: const GlyphIcon(MusicGlyphs.musicNote),
                title: const Text('默认期望音质'),
                subtitle: const Text('音源不足时自动向下兼容'),
                options: AudioQualityLevel.values,
                value: settings.preferredQuality,
                textBuilder: (q) => '${q.label} (${q.badge})',
                onChanged: notifier.setPreferredQuality,
              ),
            ],
          ),

          // 4. Karaoke Lyrics & Cover Flow Interaction
          generateSection(
            title: '逐字歌词与交互',
            items: [
              ListItem.toggle(
                leading: const GlyphIcon(MusicGlyphs.lyrics),
                title: const Text('优先匹配 AMLL 逐字歌词'),
                subtitle: const Text(
                  '自动融合人工校对逐字时间轴',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: settings.preferAmllTtml,
                onChanged: notifier.setPreferAmllTtml,
              ),
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.info),
                title: const Text('显示歌词中文翻译'),
                value: settings.showTranslation,
                onChanged: notifier.setShowTranslation,
              ),
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.resources),
                title: const Text('显示日语罗马音注音'),
                value: settings.showRomanization,
                onChanged: notifier.setShowRomanization,
              ),
              ListItem.toggle(
                leading: const GlyphIcon(MusicGlyphs.coverFlow),
                title: const Text('横屏自动进入 3D 封面流'),
                subtitle: const Text(
                  '展现带镜面倒影的专辑封面流',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: settings.autoLandscapeCoverFlow,
                onChanged: notifier.setAutoLandscapeCoverFlow,
              ),
            ],
          ),

          // 5. Typography Spring Scale
          generateSection(
            title: '文字大小',
            actions: [
              IconButtonData(
                glyph: AppGlyphs.reset,
                tooltip: '跟随系统',
                onPressed: settings.textScale == null
                    ? null
                    : () => notifier.setTextScale(null),
              ),
            ],
            items: [
              SectionRow(
                child: Row(
                  spacing: 14,
                  children: [
                    Text('小', style: AppTextStyle.footnote.of(context)),
                    Expanded(
                      child: Slider(
                        value: scale.toDouble(),
                        min: 0.85,
                        max: 1.35,
                        divisions: 10,
                        label: '${(scale * 100).round()}%',
                        onChanged: notifier.setTextScale,
                      ),
                    ),
                    Text('大', style: AppTextStyle.title3.of(context)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Interactive draggable LiquidGlass plate over vivid album spines so the user
/// can feel real-time lens refraction, rim dispersion, and spring physics!
class _OpticalGlassStage extends StatefulWidget {
  const _OpticalGlassStage();

  @override
  State<_OpticalGlassStage> createState() => _OpticalGlassStageState();
}

class _OpticalGlassStageState extends State<_OpticalGlassStage>
    with SingleTickerProviderStateMixin {
  static const _height = 148.0;

  late final Ticker _ticker = createTicker(_tick);
  final _clock = StepClock();
  final _x = SpringScalar();
  final _y = SpringScalar();
  final _plateKey = GlobalKey();
  var _held = false;

  void _tick(Duration elapsed) {
    final dt = _clock.advance(elapsed);
    final moving = _x.step(dt, Springs.lively) | _y.step(dt, Springs.lively);
    if (!moving) {
      _ticker.stop();
    }
    setState(() {});
  }

  void _grab() {
    _ticker.stop();
    setState(() => _held = true);
  }

  void _drag(Offset delta, double width) {
    final plateSize = _plateKey.currentContext?.size ?? Size.zero;
    double pull(double at, double by, double room) {
      final next = at + by;
      return next.abs() <= room ? next : at + by * 0.3;
    }

    setState(() {
      _x.x = pull(_x.x, delta.dx, (width - plateSize.width) / 2);
      _y.x = pull(_y.x, delta.dy, (_height - plateSize.height) / 2);
    });
  }

  void _drop(Velocity velocity) {
    final speed = velocity.clampMagnitude(0, 2400).pixelsPerSecond;
    _x.v = speed.dx;
    _y.v = speed.dy;
    _clock.reset();
    unawaited(_ticker.start());
    setState(() => _held = false);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return SizedBox(
      height: _height,
      child: LayoutBuilder(
        builder: (context, constraints) => ClipRSuperellipse(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(painter: _CoverSpinesPainter(colorScheme)),
              ),
              Center(
                child: Transform.translate(
                  offset: Offset(_x.x, _y.x),
                  child: MouseRegion(
                    cursor: _held
                        ? SystemMouseCursors.grabbing
                        : SystemMouseCursors.grab,
                    child: GestureDetector(
                      onPanDown: (_) => _grab(),
                      onPanCancel: () => _drop(Velocity.zero),
                      onPanUpdate: (d) => _drag(d.delta, constraints.maxWidth),
                      onPanEnd: (d) => _drop(d.velocity),
                      child: Plate(
                        key: _plateKey,
                        radius: null,
                        isPressed: _held,
                        padding: const EdgeInsets.fromLTRB(14, 11, 20, 11),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 9,
                          children: [
                            GlyphIcon(
                              AppGlyphs.liquidGlass,
                              size: 22,
                              color: colorScheme.onSurface,
                            ),
                            Text(
                              '拖一拖这块液态玻璃',
                              style: AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverSpinesPainter extends CustomPainter {
  const _CoverSpinesPainter(this.colorScheme);

  final ColorScheme colorScheme;
  static const _rises = [0.16, 0.34, 0.08, 0.26, 0.42, 0.12, 0.3, 0.2];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = SurfaceLevel.inset.colorOf(colorScheme),
    );
    const width = 58.0;
    const gap = 10.0;
    final count = (size.width / (width + gap)).ceil() + 1;
    final left = (size.width - count * (width + gap) + gap) / 2;
    for (var i = 0; i < count; i++) {
      final color = Color(flowSeedColors[i % flowSeedColors.length]);
      final top = size.height * _rises[i % _rises.length];
      final cover = Rect.fromLTRB(
        left + i * (width + gap),
        top,
        left + i * (width + gap) + width,
        size.height + 12,
      );
      canvas.drawRSuperellipse(
        RSuperellipse.fromRectAndRadius(cover, const Radius.circular(8)),
        Paint()..color = color,
      );
      final line = Paint()..color = const Color(0xE6FFFFFF);
      for (final (idx, share) in const [0.72, 0.5, 0.62, 0.34].indexed) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              cover.left + 9,
              cover.top + 14 + idx * (idx == 0 ? 0 : 11) + (idx > 0 ? 5 : 0),
              (width - 18) * share,
              idx == 0 ? 7 : 4,
            ),
            const Radius.circular(4),
          ),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CoverSpinesPainter oldDelegate) =>
      oldDelegate.colorScheme != colorScheme;
}

class _GlassLookThumb extends StatelessWidget implements ListLeadingSpace {
  const _GlassLookThumb({required this.look});

  static const _size = Size(46, 32);
  final GlassLook look;

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      const ListLeadingFit.ink(0);

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: _size,
    painter: _GlassLookThumbPainter(look, context.colorScheme),
  );
}

class _GlassLookThumbPainter extends CustomPainter {
  const _GlassLookThumbPainter(this.look, this.colorScheme);

  final GlassLook look;
  final ColorScheme colorScheme;

  static const _bars = [
    (0.0, 12.0, 0xFFEC4949),
    (14.0, 12.0, 0xFF007AFF),
    (28.0, 8.0, 0xFF34C759),
    (38.0, 10.0, 0xFFAF52DE),
  ];

  void _paintBars(Canvas canvas, Size size, {double blur = 0}) {
    for (final (left, width, color) in _bars) {
      canvas.drawRect(
        Rect.fromLTWH(left, 0, width, size.height),
        Paint()
          ..color = Color(color)
          ..maskFilter = blur > 0
              ? MaskFilter.blur(BlurStyle.normal, blur)
              : null,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RSuperellipse.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    final plate = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width - 12,
      height: 15,
    );
    final pill = RRect.fromRectAndRadius(plate, const Radius.circular(8));
    final ground = Paint()..color = SurfaceLevel.inset.colorOf(colorScheme);
    final solid = SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme);
    canvas
      ..save()
      ..clipRSuperellipse(frame)
      ..drawRect(Offset.zero & size, ground);
    _paintBars(canvas, size);
    canvas
      ..save()
      ..clipRRect(pill);
    switch (look) {
      case GlassLook.opaque:
        canvas.drawRect(plate, Paint()..color = solid);
      case GlassLook.frosted:
        canvas.drawRect(plate, ground);
        _paintBars(canvas, size, blur: 4);
        canvas.drawRect(plate, Paint()..color = solid.withValues(alpha: 0.62));
      case GlassLook.clear:
        canvas
          ..save()
          ..translate(size.width / 2, 0)
          ..scale(0.8, 1)
          ..translate(-size.width / 2, 0);
        _paintBars(canvas, size);
        canvas
          ..restore()
          ..drawRect(plate, Paint()..color = solid.withValues(alpha: 0.34));
    }
    canvas.restore();
    if (look != GlassLook.opaque) {
      canvas.drawRRect(
        pill.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.9),
              Colors.white.withValues(alpha: 0.25),
              Colors.white.withValues(alpha: 0.7),
            ],
          ).createShader(plate),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassLookThumbPainter oldDelegate) =>
      oldDelegate.look != look || oldDelegate.colorScheme != colorScheme;
}

class _SeedSwatch extends StatelessWidget {
  const _SeedSwatch({
    super.key,
    required this.color,
    required this.selected,
    required this.onPressed,
  });

  final int color;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: PressSurface(
      fill: Colors.transparent,
      shape: AppShape.circle,
      onPressed: onPressed,
      child: SpringBuilder(
        value: selected ? 1 : 0,
        spring: Springs.lively,
        builder: (context, t, _) => CustomPaint(
          size: const Size.square(44),
          painter: _SeedSwatchPainter(Color(color), t),
        ),
      ),
    ),
  );
}

class _SeedSwatchPainter extends CustomPainter {
  const _SeedSwatchPainter(this.color, this.picked);

  final Color color;
  final double picked;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.drawCircle(center, radius - 2 - 5 * picked, Paint()..color = color);
    if (picked > 0.01) {
      canvas.drawCircle(
        center,
        radius - 1.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * picked.clamp(0.0, 1.0)
          ..color = color.withValues(alpha: picked.clamp(0.0, 1.0)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SeedSwatchPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.picked != picked;
}

class SectionRow extends StatelessWidget {
  const SectionRow({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 14, 20, 14),
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecorationListItem(
    contentPadding: padding,
    minVerticalPadding: 0,
    title: Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: child,
    ),
  );
}

class Choices extends StatelessWidget {
  const Choices({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SectionRow(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: child,
    ),
  );
}
