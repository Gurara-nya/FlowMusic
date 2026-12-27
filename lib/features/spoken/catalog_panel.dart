import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/messages.dart';
import '../../core/spoken/catalog.dart';
import '../../core/spoken/spoken_shelf.dart';
import '../../ui/ui.dart';

String spokenTime(Duration value) {
  String digits(int number) => number.toString().padLeft(2, '0');
  final hours = value.inHours;
  return '${hours > 0 ? "$hours:" : ""}${digits(value.inMinutes % 60)}:${digits(value.inSeconds % 60)}';
}

class SpokenArtwork extends StatelessWidget {
  const SpokenArtwork(this.url, {super.key, this.radius = FlowRadius.row});
  final String? url;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(radius),
      child: MusicArtwork.network(
        url,
        placeholder: ColoredBox(
          color: Color.alphaBlend(
            cs.primary.withValues(alpha: .09),
            SurfaceLevel.card.colorOf(cs),
          ),
          child: Center(
            child: GlyphIcon(MusicGlyphs.volume, color: cs.primary, size: 24),
          ),
        ),
      ),
    );
  }
}

class CatalogPanel extends StatelessWidget {
  const CatalogPanel({
    super.key,
    required this.catalog,
    required this.onOpen,
    required this.onPlay,
    required this.onPage,
    required this.onWeb,
  });
  final SpokenCatalog catalog;
  final ValueChanged<SpokenEntry> onOpen;
  final ValueChanged<SpokenEntry?> onPlay;
  final ValueChanged<bool> onPage;
  final VoidCallback onWeb;

  @override
  Widget build(BuildContext context) {
    final albums = catalog.albums;
    final episodes = catalog.episodes;
    final margin = context.listInsets.margin;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.35);
    final cs = context.colorScheme;
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12, top: 16),
      child: Text(
        text,
        style: AppTextStyle.title3.of(context, emphasized: true),
      ),
    );
    SliverPadding wrap(Widget item) => SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverToBoxAdapter(child: item),
    );
    return ColoredBox(
      color: SurfaceLevel.page.colorOf(cs),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 14.0;
          final useful = math.max(1.0, box.maxWidth - margin * 2);
          final columns = ((useful + gap) / (154 * scale)).floor().clamp(
            useful > 260 ? 2 : 1,
            8,
          );
          final size = (useful - (columns - 1) * gap) / columns;
          final heading = switch (catalog.kind) {
            CatalogKind.search => '“${catalog.title}”',
            CatalogKind.home => '今日推荐',
            CatalogKind.subscriptions => '我的订阅',
            _ => catalog.title,
          };
          final pageKey =
              '${catalog.kind.name}-${catalog.page?.id ?? catalog.title}-${catalog.entries.firstOrNull?.page.key ?? 0}';
          return CustomScrollView(
            key: PageStorageKey('series-$pageKey'),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              if (catalog.page != null)
                wrap(
                  _Header(
                    catalog: catalog,
                    onPlay: () => onPlay(null),
                    onWeb: onWeb,
                  ),
                )
              else
                wrap(
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Text(
                      heading,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyle.title2.of(context, emphasized: true),
                    ),
                  ),
                ),
              if (albums.isNotEmpty) ...[
                wrap(title('专辑 · ${albums.length}')),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: gap,
                      mainAxisExtent: size + 72 * scale,
                    ),
                    itemCount: albums.length,
                    itemBuilder: (context, i) {
                      final item = albums[i];
                      return LiftedPress(
                        key: ValueKey('album-${item.page.id}'),
                        child: PressSurface(
                          fill: const Color(0x00000000),
                          shape: AppShape.all(FlowRadius.row),
                          onPressed: () => onOpen(item),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox.square(
                                dimension: size,
                                child: SpokenArtwork(item.cover),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.subheadline.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                              if (item.subtitle.isNotEmpty)
                                Text(
                                  item.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyle.footnote
                                      .of(context)
                                      .copyWith(color: cs.onSurfaceVariant),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (episodes.isNotEmpty) ...[
                wrap(
                  title(
                    catalog.kind == CatalogKind.album
                        ? (catalog.countLabel.isEmpty
                              ? '分集 · 本页 ${episodes.length} 集'
                              : '共 ${catalog.countLabel} 集 · 本页 ${episodes.length} 集')
                        : '单集 · ${episodes.length}',
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: margin),
                  sliver: SliverList.builder(
                    itemCount: episodes.length,
                    itemBuilder: (context, i) {
                      final row = episodes[i];
                      return _EpisodeRow(
                        key: ValueKey('episode-${row.page.id}'),
                        item: row,
                        number: i + 1,
                        showImage: catalog.page == null,
                        onOpen: () => onOpen(row),
                        onPlay: () => onPlay(row),
                      );
                    },
                  ),
                ),
              ],
              if (catalog.entries.isEmpty && catalog.page == null)
                wrap(
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Column(
                      spacing: 14,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          catalog.kind == CatalogKind.subscriptions
                              ? '暂时没有可显示的订阅'
                              : '没有可显示的结果',
                          style: AppTextStyle.headline.of(context),
                        ),
                        TonalButton(label: '在官网查看', onPressed: onWeb),
                      ],
                    ),
                  ),
                ),
              if (catalog.hasPrevious || catalog.hasMore)
                wrap(
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        if (catalog.hasPrevious)
                          TonalButton(
                            label: '上一页',
                            onPressed: () => onPage(false),
                          ),
                        if (catalog.hasMore)
                          TonalButton(
                            label: '下一页',
                            onPressed: () => onPage(true),
                          ),
                      ],
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.catalog,
    required this.onPlay,
    required this.onWeb,
  });
  final SpokenCatalog catalog;
  final VoidCallback onPlay, onWeb;
  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final sub = AppTextStyle.footnote
        .of(context)
        .copyWith(color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: Color.alphaBlend(
            cs.primary.withValues(alpha: .06),
            SurfaceLevel.card.colorOf(cs),
          ),
          shape: AppShape.all(FlowRadius.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: 16,
                children: [
                  SizedBox.square(
                    dimension: (MediaQuery.sizeOf(context).width * .24).clamp(
                      74,
                      146,
                    ),
                    child: SpokenArtwork(catalog.cover),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          catalog.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.headline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Text(
                          catalog.subtitle.isNotEmpty
                              ? catalog.subtitle
                              : catalog.page!.kind.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: sub,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (catalog.summary.isNotEmpty)
                Text(
                  catalog.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: sub,
                ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (catalog.canPlay || catalog.episodes.any((t) => t.canPlay))
                    FilledButton(
                      onPressed: onPlay,
                      child: Text(
                        catalog.kind == CatalogKind.album ? '开始收听' : '播放本集',
                      ),
                    ),
                  TonalButton(label: '官网详情', onPressed: onWeb),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeRow extends ConsumerWidget {
  const _EpisodeRow({
    super.key,
    required this.item,
    required this.number,
    required this.showImage,
    required this.onOpen,
    required this.onPlay,
  });
  final SpokenEntry item;
  final int number;
  final bool showImage;
  final VoidCallback onOpen, onPlay;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final saved = ref.watch(
      spokenShelfProvider.select(
        (list) => list.any((v) => v.page == item.page && v.saved),
      ),
    );
    final sub = AppTextStyle.footnote
        .of(context)
        .copyWith(color: cs.onSurfaceVariant);
    final meta = [
      if (item.subtitle.isNotEmpty) item.subtitle,
      if (item.duration > Duration.zero) spokenTime(item.duration),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(
            child: PressSurface(
              onPressed: item.canPlay ? onPlay : onOpen,
              fill: const Color(0x00000000),
              shape: AppShape.all(FlowRadius.row),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    if (showImage)
                      SizedBox.square(
                        dimension: 46,
                        child: SpokenArtwork(
                          item.cover,
                          radius: FlowRadius.thumbnail,
                        ),
                      )
                    else
                      SizedBox(
                        width: 26,
                        child: Center(child: Text('$number', style: sub)),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          if (meta.isNotEmpty)
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: sub,
                            ),
                        ],
                      ),
                    ),
                    if (item.canPlay)
                      GlyphIcon(MusicGlyphs.play, size: 18, color: cs.primary),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: GlyphIcon(
              saved ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
              size: 18,
            ),
            tooltip: saved ? '取消收藏' : '收藏本集',
            onPressed: () async {
              final ok = await ref
                  .read(spokenShelfProvider.notifier)
                  .visit(item.page, item.title, toggle: true);
              if (!ok) showFlowBanner('暂时未能保存');
            },
          ),
          IconButton(
            icon: const GlyphIcon(AppGlyphs.chevronForward, size: 14),
            tooltip: '单集详情',
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}
