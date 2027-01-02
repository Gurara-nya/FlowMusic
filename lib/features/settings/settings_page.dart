import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show appBuildName, appBuildNumber;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/messages.dart';
import '../../core/models/music_models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/update/update_controller.dart';
import '../../ui/ui.dart';
import '../explore/explore_page.dart';
import '../library/login_sheet.dart';
import 'update_card.dart';

const _styleNames = {
  ColorStyle.vivid: '鲜明',
  ColorStyle.tinted: '染色',
  ColorStyle.soft: '柔和',
  ColorStyle.monochrome: '黑白',
};

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    final scale =
        settings.textScale ??
        MediaQuery.textScalerOf(context).scale(1).clamp(0.85, 1.35);

    return MusicPage(
      hasSources: false,
      onRefresh: () async {
        await ref.read(appUpdateProvider.notifier).check();
        if (!context.mounted) return;
        final update = ref.read(appUpdateProvider);
        if (update.release != null || update.phase == UpdatePhase.failed) {
          await showUpdateSheet(context);
        } else if (update.message.isNotEmpty) {
          BannerHost.maybeOf(context)?.show(update.message);
        }
      },
      title: '设置',
      body: SectionsView(
        // SectionsView already adds the measured floating bars and safe area.
        bottom: 22,
        children: [
          generateSection(
            title: '光学液态玻璃',
            items: [
              Choices(
                child: ChoiceBar<GlassLook>(
                  segments: [
                    for (final look in GlassLook.values) (look, look.label),
                  ],
                  value: settings.glassLook,
                  onChanged: notifier.setGlassLook,
                ),
              ),
            ],
          ),

          // 2. Dynamic Cover HCT Color & Appearance
          generateSection(
            title: '流光色彩与明暗',
            items: [
              Choices(
                child: ChoiceBar<ThemeMode>(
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
                  '切歌时平滑过渡到新配色',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: settings.dynamicCoverTheme,
                onChanged: notifier.setDynamicCoverTheme,
              ),
              Choices(
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Keep 44 dp targets even on small phones. During resize
                    // the same keyed swatches slide between one and two rows.
                    final perLine = box.maxWidth >= 44 * flowSeedColors.length
                        ? flowSeedColors.length
                        : flowSeedColors.length ~/ 2;
                    final gap = (box.maxWidth - 44 * perLine) / (perLine - 1);
                    return MotionWrap(
                      spacing: gap.clamp(0.0, 80.0),
                      runSpacing: 8,
                      children: [
                        for (final c in flowSeedColors)
                          _SeedSwatch(
                            key: ValueKey(c),
                            color: c,
                            selected: c == settings.seedColor,
                            onPressed: () => notifier.setSeedColor(c),
                          ),
                      ],
                    );
                  },
                ),
              ),
              Choices(
                child: ChoiceBar<ColorStyle>(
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
            title: '账号与音源',
            items: [
              ListItem(
                leading: const GlyphIcon(MusicGlyphs.user),
                title: Text(settings.accountProfile?.nickname ?? '连接网易云音乐账号'),
                subtitle: Text(
                  settings.isLoggedIn ? '已加密直连 · 点击退出' : '扫码或 Cookie 同步云端歌单',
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
              ListItem(
                leading: const GlyphIcon(MusicGlyphs.volume),
                title: Text(
                  settings.ximalayaAccountProfile?.nickname ?? '连接喜马拉雅账号',
                ),
                subtitle: Text(
                  settings.isXimalayaLoggedIn
                      ? '已加密直连 · 点击退出'
                      : '扫码或 Cookie 同步订阅与收听进度',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () {
                  if (settings.isXimalayaLoggedIn) {
                    notifier.logoutXimalaya();
                    showFlowBanner('已退出喜马拉雅账号');
                  } else {
                    XimalayaLoginSheet.show(context);
                  }
                },
              ),
              ListItem<String>.input(
                leading: const GlyphIcon(AppGlyphs.sliders),
                title: const Text('喜马拉雅兜底 API 地址'),
                subtitle: Text(
                  settings.ximalayaCustomApiBaseUrl.isEmpty
                      ? '留空默认纯内置直连'
                      : settings.ximalayaCustomApiBaseUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                dialogTitle: '喜马拉雅兜底 API 地址',
                hintText: '留空即纯内置直连，或填入自定义代理地址',
                value: settings.ximalayaCustomApiBaseUrl,
                resetValue: '',
                onChanged: (val) {
                  if (val != null) {
                    notifier.setXimalayaCustomApiBaseUrl(val);
                  }
                },
              ),
              ListItem<AudioQualityLevel>.options(
                leading: const GlyphIcon(MusicGlyphs.musicNote),
                title: const Text('默认音质'),
                subtitle: const Text('不可用时自动降档'),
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
                  '使用人工校对的时间轴',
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
              if (defaultTargetPlatform == TargetPlatform.windows)
                ListItem.toggle(
                  leading: const GlyphIcon(MusicGlyphs.volume),
                  title: const Text('关闭窗口时最小化到系统托盘'),
                  subtitle: const Text(
                    '点击右上角 × 退入右下角托盘继续后台播放',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: settings.closeToTray,
                  onChanged: notifier.setCloseToTray,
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
          generateSection(
            title: '软件更新',
            items: [
              const SectionRow(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 16),
                child: UpdateCard(),
              ),
              ListItem.toggle(
                leading: const GlyphIcon(AppGlyphs.refresh),
                title: const Text('启动时检查更新'),
                subtitle: const Text('每 12 小时最多一次，仅提醒'),
                value: ref.watch(automaticChecksProvider),
                onChanged: ref
                    .read(automaticChecksProvider.notifier)
                    .setEnabled,
              ),
            ],
          ),
          if (appBuildName != null && appBuildNumber != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                '流光音乐  $appBuildName（$appBuildNumber）',
                textAlign: TextAlign.center,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: context.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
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
    final radius = size.shortestSide / 2 - 2;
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
