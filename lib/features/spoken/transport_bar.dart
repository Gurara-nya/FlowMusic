import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/spoken/transport.dart';
import '../../core/spoken/site_reader.dart';
import '../../design_system/fluid_artwork_background.dart';
import '../../ui/ui.dart';
import 'catalog_panel.dart';

/// Shares the music player's interruptible expansion gesture. The cover and
/// progress rail each keep one render object for the whole transition.
class SpokenTransportBar extends ConsumerWidget {
  const SpokenTransportBar({super.key, this.onSearch, this.onRefresh});
  final VoidCallback? onSearch, onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(spokenTransportProvider);
    final dark = watchFlowTheme(ref, Brightness.dark);
    final size = MediaQuery.sizeOf(context);
    final compact = size.height - MediaQuery.viewInsetsOf(context).bottom < 480;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    final barHeight = (compact ? 68.0 : 104.0) + (scale - 1) * 46;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final media = player.media;
        return SpringReveal(
          visible: media != null,
          axis: Axis.vertical,
          alignment: Alignment.bottomCenter,
          child: media == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(12, 5, 12, 9),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: FlowGeometry.maxDock,
                      ),
                      child: ExpandingSurface(
                        builder: (context, anchor, value, toggle) =>
                            _SpokenFlight(
                              anchor: anchor,
                              player: player,
                              media: media,
                              amount: value,
                              toggle: toggle,
                              compact: compact,
                              dark: dark,
                              onSearch: onSearch,
                              onRefresh: onRefresh,
                            ),
                        child: SizedBox(
                          height: barHeight,
                          width: double.infinity,
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _SpokenFlight extends StatelessWidget {
  const _SpokenFlight({
    required this.media,
    required this.player,
    required this.anchor,
    required this.amount,
    required this.toggle,
    required this.compact,
    required this.dark,
    this.onSearch,
    this.onRefresh,
  });
  final VoidCallback? onSearch, onRefresh;
  final SpokenMedia media;
  final SpokenTransport player;
  final Rect anchor;
  final ValueListenable<double> amount;
  final VoidCallback toggle;
  final bool compact;
  final ThemeData dark;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    // The overlay occupies the entire view. The scaffold's MediaQuery
    // has already consumed the navigation inset and added its own header.
    final view = View.of(context);
    final safe = EdgeInsets.fromViewPadding(
      view.viewPadding,
      view.devicePixelRatio,
    );
    final mini = Color.alphaBlend(
      cs.primary.withValues(alpha: .08),
      SurfaceLevel.card.colorOf(cs),
    );
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1)
        .clamp(1.0, 1.35);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final bounds = Offset.zero & size;
        final usable = safe.deflateRect(bounds);
        final wide = usable.width > usable.height * 1.08;
        final panelWidth = math.max(
          88.0,
          math.min(480.0, wide ? usable.width * .48 : usable.width - 40),
        );
        final controlsHeight = math
            .min(
              wide ? usable.height - 56 : usable.height * .475,
              250.0 * textScale,
            )
            .clamp(112.0, 338.0);
        final space = math.max(
          56.0,
          wide ? usable.height - 82 : usable.height - 96 - controlsHeight,
        );
        final side = math.min(
          500.0,
          math.min(space, wide ? usable.width * .40 : panelWidth),
        );
        final artwork = Rect.fromCenter(
          center: Offset(
            wide ? usable.left + usable.width * .25 : usable.center.dx,
            wide
                ? usable.center.dy + 21
                : usable.top + (usable.height - controlsHeight) * .5 + 19,
          ),
          width: side,
          height: side,
        );
        final controls = Rect.fromCenter(
          center: Offset(
            wide ? usable.left + usable.width * .738 : usable.center.dx,
            wide
                ? usable.center.dy + 18
                : math.min(
                    usable.bottom - controlsHeight * .5 - 12,
                    artwork.bottom + 30 + controlsHeight * .5,
                  ),
          ),
          width: panelWidth,
          height: controlsHeight,
        );
        final miniCover = Rect.fromLTWH(
          anchor.left + 11,
          anchor.top + 11,
          46,
          46,
        );
        final miniControls = Rect.fromLTWH(
          miniCover.right + 11,
          anchor.top + 5,
          math.max(0, anchor.width - 76),
          anchor.height - (compact ? 10 : 42),
        );
        final miniRail = Rect.fromLTWH(
          anchor.left + 12,
          anchor.bottom - 42,
          anchor.width - 24,
          38,
        );
        final fullRail = Rect.fromLTWH(
          controls.left,
          controls.top + controls.height * .415,
          controls.width,
          math.min(46, controls.height * .24),
        );
        final quick = _CompactRow(media: media, player: player, toggle: toggle);
        final expanded = Theme(
          data: dark,
          child: _SpokenActions(
            media: media,
            player: player,
            area: controls.size,
          ),
        );
        final flow = FluidArtworkBackground(
          artworkUrl: media.cover,
          playing: media.playing,
          forceDark: true,
        );
        return ValueListenableBuilder<double>(
          valueListenable: amount,
          builder: (context, value, _) {
            final t = SurfaceMotion.progress(value);
            final frame = Rect.lerp(anchor, bounds, t)!;
            final art = Rect.lerp(miniCover, artwork, t)!;
            final rail = Rect.lerp(miniRail, fullRail, t)!;
            final radius = lerpDouble(FlowRadius.player, 0, t)!;
            final detail = Curves.easeOut.transform(
              ((t - .37) / .63).clamp(0, 1),
            );
            final brief = 1 - Curves.easeIn.transform((t / .42).clamp(0, 1));
            return Stack(
              fit: StackFit.expand,
              children: [
                if (t > 0)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: toggle,
                    child: ColoredBox(
                      color: const Color(0xff08090d).withValues(alpha: t * .6),
                    ),
                  ),
                Positioned.fromRect(
                  rect: frame,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: t < .38 ? toggle : null,
                    child: ClipRSuperellipse(
                      borderRadius: BorderRadius.circular(radius),
                      child: ColoredBox(
                        color: Color.lerp(mini, const Color(0xff15141a), t)!,
                        child: Align(
                          alignment: Alignment.center,
                          child: t == 0
                              ? null
                              : OverflowBox(
                                  minWidth: size.width,
                                  maxWidth: size.width,
                                  minHeight: size.height,
                                  maxHeight: size.height,
                                  child: Fade.content(opacity: t, child: flow),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (brief > 0)
                  Positioned.fromRect(
                    rect: miniControls.translate(0, -12 * t),
                    child: IgnorePointer(
                      ignoring: t > .1,
                      child: Fade.content(opacity: brief, child: quick),
                    ),
                  ),
                if (detail > 0)
                  Positioned.fromRect(
                    rect: controls.translate(0, 30 * (1 - detail)),
                    child: IgnorePointer(
                      ignoring: t < .85,
                      child: Fade.content(opacity: detail, child: expanded),
                    ),
                  ),
                Positioned.fromRect(
                  key: const ValueKey('spoken-cover-slot'),
                  rect: art,
                  child: GestureDetector(
                    key: const ValueKey('spoken-cover'),
                    behavior: HitTestBehavior.opaque,
                    onTap: toggle,
                    child: SpokenArtwork(
                      media.cover,
                      radius: lerpDouble(17, FlowRadius.card, t)!,
                    ),
                  ),
                ),
                if (!compact || detail > 0)
                  Positioned.fromRect(
                    key: const ValueKey('spoken-rail-slot'),
                    rect: rail,
                    child: IgnorePointer(
                      ignoring: t > .05 && t < .95,
                      child: Fade.content(
                        opacity: compact ? detail : 1,
                        child: Theme(
                          data: t < .5 ? Theme.of(context) : dark,
                          child: _SpokenRail(media: media, player: player),
                        ),
                      ),
                    ),
                  ),
                if (detail > 0)
                  Positioned(
                    top: usable.top + 6,
                    left: usable.left + 14,
                    right: safe.right + 14,
                    child: Fade.content(
                      opacity: detail,
                      child: Theme(
                        data: dark,
                        child: Row(
                          children: [
                            IconButton(
                              key: const ValueKey('spoken-collapse'),
                              tooltip: '返回分集',
                              icon: const GlyphIcon(AppGlyphs.chevronDown),
                              onPressed: toggle,
                            ),
                            Expanded(
                              child: Center(
                                child: Text(
                                  '喜马拉雅',
                                  style: AppTextStyle.subheadline
                                      .of(context)
                                      .copyWith(color: const Color(0xffeeeeef)),
                                ),
                              ),
                            ),
                            if (onSearch != null && onRefresh != null)
                              TonalButtonGroup(
                                children: [
                                  AppBarActionButton(
                                    data: IconButtonData(
                                      glyph: Glyphs.search,
                                      tooltip: '搜索',
                                      onPressed: () {
                                        toggle();
                                        onSearch!();
                                      },
                                    ),
                                  ),
                                  AppBarActionButton(
                                    data: IconButtonData(
                                      glyph: AppGlyphs.refresh,
                                      tooltip: '刷新',
                                      onPressed: onRefresh!,
                                    ),
                                  ),
                                ],
                              )
                            else
                              IconButton(
                                tooltip: '分集列表',
                                icon: const GlyphIcon(MusicGlyphs.queue),
                                onPressed: toggle,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CompactRow extends StatelessWidget {
  const _CompactRow({
    required this.media,
    required this.player,
    required this.toggle,
  });
  final SpokenMedia media;
  final SpokenTransport player;
  final VoidCallback toggle;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final tiny = box.maxWidth < 205;
      return Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: toggle,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  media.title,
                  maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.15
                      ? 1
                      : 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
              ),
            ),
          ),
          if (media.hasPrevious && box.maxWidth > 280)
            IconButton(
              icon: const GlyphIcon(MusicGlyphs.skipPrevious, size: 20),
              tooltip: '上一集',
              onPressed: () => player.invoke(SiteAction.previous),
            ),
          IconButton(
            icon: GlyphIcon(
              media.playing ? MusicGlyphs.pause : MusicGlyphs.play,
              size: 22,
            ),
            tooltip: media.playing ? '暂停' : '继续播放',
            onPressed: player.toggle,
          ),
          if (media.hasNext && !tiny)
            IconButton(
              icon: const GlyphIcon(MusicGlyphs.skipNext, size: 20),
              tooltip: '下一集',
              onPressed: () => player.invoke(SiteAction.next),
            ),
        ],
      );
    },
  );
}

class _SpokenActions extends StatelessWidget {
  const _SpokenActions({
    required this.media,
    required this.player,
    required this.area,
  });
  final SpokenMedia media;
  final SpokenTransport player;
  final Size area;
  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Stack(
      key: const ValueKey('spoken-expanded-controls'),
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: area.height * .40,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: area.width,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 5,
                  children: [
                    Text(
                      media.title,
                      style: AppTextStyle.title2
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      player.waiting ? '正在缓冲…' : '喜马拉雅 · 有声节目',
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: area.height * .30,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              spacing: 8,
              children: [
                if (media.seekable) _Jump(player: player, delta: -15),
                if (media.hasPrevious)
                  IconButton(
                    icon: const GlyphIcon(MusicGlyphs.skipPrevious, size: 24),
                    tooltip: '上一集',
                    onPressed: () => player.invoke(SiteAction.previous),
                  ),
                PressSurface(
                  fill: cs.onSurface,
                  shape: AppShape.full,
                  onPressed: player.toggle,
                  child: SizedBox.square(
                    dimension: 68,
                    child: Center(
                      child: GlyphIcon(
                        media.playing ? MusicGlyphs.pause : MusicGlyphs.play,
                        size: 30,
                        color: cs.surface,
                      ),
                    ),
                  ),
                ),
                if (media.hasNext)
                  IconButton(
                    icon: const GlyphIcon(MusicGlyphs.skipNext, size: 24),
                    tooltip: '下一集',
                    onPressed: () => player.invoke(SiteAction.next),
                  ),
                if (media.seekable) _Jump(player: player, delta: 15),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Jump extends StatelessWidget {
  const _Jump({required this.player, required this.delta});
  final SpokenTransport player;
  final int delta;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: delta > 0 ? '前进 15 秒' : '后退 15 秒',
    child: PressSurface(
      key: ValueKey(delta > 0 ? 'spoken-plus15' : 'spoken-minus15'),
      fill: const Color(0x00000000),
      shape: AppShape.full,
      onPressed: () =>
          player.seek((player.media?.position.inSeconds ?? 0) + delta),
      child: SizedBox.square(
        dimension: 46,
        child: Center(
          child: Text(
            delta > 0 ? '+15' : '−15',
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ),
      ),
    ),
  );
}

class _SpokenRail extends StatefulWidget {
  const _SpokenRail({required this.media, required this.player});
  final SpokenMedia media;
  final SpokenTransport player;
  @override
  State<_SpokenRail> createState() => _RailState();
}

class _RailState extends State<_SpokenRail> {
  double? _seek;
  int _generation = 0;
  @override
  void didUpdateWidget(_SpokenRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.media.title != oldWidget.media.title) {
      _generation++;
      _seek = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final total = media.duration.inSeconds;
    final at = _seek?.round() ?? media.position.inSeconds;
    final time = AppTextStyle.caption1
        .of(context)
        .copyWith(color: context.colorScheme.onSurfaceVariant);
    if (total <= 0) return Center(child: Text('进度由官网控制', style: time));
    return Row(
      spacing: 7,
      children: [
        Text(spokenTime(Duration(seconds: at)), style: time),
        Expanded(
          child: media.seekable
              ? SpringBuilder(
                  value:
                      media.position.inMilliseconds /
                      media.duration.inMilliseconds,
                  spring: Springs.layout,
                  epsilon: .00001,
                  builder: (context, fraction, _) => Slider(
                    min: 0,
                    max: total.toDouble(),
                    value: (_seek ?? fraction * total).clamp(
                      0,
                      total.toDouble(),
                    ),
                    onChanged: (v) => setState(() {
                      _generation++;
                      _seek = v;
                    }),
                    onChangeEnd: (v) async {
                      final ticket = ++_generation;
                      final ok = await widget.player.seek(v.round());
                      if (ok) {
                        await Future<void>.delayed(
                          const Duration(milliseconds: 480),
                        );
                      }
                      if (mounted && _generation == ticket) {
                        setState(() => _seek = null);
                      }
                    },
                  ),
                )
              : Text('官网控制', textAlign: TextAlign.center, style: time),
        ),
        Text(spokenTime(media.duration), style: time),
      ],
    );
  }
}
