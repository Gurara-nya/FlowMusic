import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/spoken/ximalaya_site.dart';
import '../../ui/ui.dart';

/// Resume the same official player without inventing a native audio status.
class SpokenDock extends ConsumerWidget {
  const SpokenDock({super.key, required this.height, required this.share});
  final double height, share;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.read(spokenWindowProvider.notifier);
    final cs = context.colorScheme;
    final tone = SurfaceLevel.card.colorOf(cs);
    final glass = LiquidGlassScope.of(context);
    final radius = BorderRadius.circular(FlowRadius.player);
    final contents = Padding(
      padding: const EdgeInsets.all(FlowGeometry.dockInset),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: PressSurface(
              key: const ValueKey('xm-return'),
              fill: const Color(0x00000000),
              onPressed: session.show,
              shape: AppShape.all(FlowRadius.player - FlowGeometry.dockInset),
              child: Row(
                spacing: 12,
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Color.alphaBlend(
                          cs.primary.withValues(alpha: .16),
                          tone,
                        ),
                        shape: AppShape.all(
                          FlowRadius.player - FlowGeometry.dockInset,
                        ),
                      ),
                      child: Center(
                        child: GlyphIcon(
                          MusicGlyphs.volume,
                          size: 24,
                          color: cs.primary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          '喜马拉雅',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          '返回官方播放器',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const GlyphIcon(AppGlyphs.chevronUp, size: 16),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: '关闭网页并停止收听',
            key: const ValueKey('xm-stop'),
            icon: const GlyphIcon(AppGlyphs.close, size: 18),
            onPressed: session.close,
          ),
        ],
      ),
    );
    final opacity = share.clamp(0.0, 1.0);
    return IgnorePointer(
      ignoring: opacity < .85,
      child: Transform.translate(
        offset: Offset(0, (height + 40) * (1 - opacity)),
        child: Fade.content(
          opacity: opacity,
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: glass
                ? LiquidGlass(
                    style: LiquidGlassStyle.floatingBar(
                      cs,
                      tint: tone.withValues(alpha: .42),
                    ),
                    borderRadius: radius,
                    shadows: dockShadows(cs),
                    child: contents,
                  )
                : DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tone,
                      shape: AppShape.all(FlowRadius.player),
                      shadows: dockShadows(cs),
                    ),
                    child: contents,
                  ),
          ),
        ),
      ),
    );
  }
}
