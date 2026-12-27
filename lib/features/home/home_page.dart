import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/cover_flow_view.dart';
import '../../ui/ui.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/plate.dart';
import '../detail/collection_detail_page.dart';

// These endpoints have different cache and network latencies. The first
// usable shelf is allowed to paint before the other requests settle.
final _songs = FutureProvider<List<Track>>((ref) {
  ref.watch(appSettingsProvider.select((s) => s.accountProfile?.userId));
  return ref.watch(neteaseClientProvider).fetchDailyRecommendedSongs();
});
final recommendedPlaylistsProvider = FutureProvider<List<PlaylistSummary>>((
  ref,
) {
  ref.watch(appSettingsProvider.select((s) => s.accountProfile?.userId));
  return ref.watch(neteaseClientProvider).fetchRecommendedPlaylists(limit: 16);
});
final _charts = FutureProvider<List<PlaylistSummary>>((ref) async {
  final result = await ref.watch(neteaseClientProvider).fetchToplists();
  return result.take(10).toList(growable: false);
});

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scrollController = ScrollController();
  bool? _manualCoverFlow;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    // Keep the previous data visible and wait for the last request only
    // when ending an explicit pull-to-refresh.
    try {
      await Future.wait<Object>([
        ref.refresh(_songs.future),
        ref.refresh(recommendedPlaylistsProvider.future),
        ref.refresh(_charts.future),
      ]);
    } catch (_) {
      // Each section reports its own retry action.
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(_songs);
    final lists = ref.watch(recommendedPlaylistsProvider);
    final charts = ref.watch(_charts);
    final tracks = songs.value ?? const <Track>[];
    final playlists = lists.value ?? const <PlaylistSummary>[];
    final toplists = charts.value ?? const <PlaylistSummary>[];
    final failed =
        !songs.hasValue &&
        !lists.hasValue &&
        !charts.hasValue &&
        songs.hasError &&
        lists.hasError &&
        charts.hasError;
    final (loggedIn, autoCover) = ref.watch(
      appSettingsProvider.select(
        (s) => (s.isLoggedIn, s.autoLandscapeCoverFlow),
      ),
    );
    final size = ViewScope.sizeOf(context);
    final isMobileLandscape = size.width > size.height && size.height < 520;
    final showCoverFlow = _manualCoverFlow ?? (isMobileLandscape && autoCover);
    final hPad = context.listInsets.margin;

    return Scaffold(
      title: '推荐',
      isLoading: songs.isLoading || lists.isLoading || charts.isLoading,
      iconActions: [
        IconButtonData(
          glyph: showCoverFlow ? AppGlyphs.dashboard : MusicGlyphs.coverFlow,
          tooltip: showCoverFlow ? '切换到推荐货架' : '切换到 3D 封面流',
          onPressed: () => setState(() => _manualCoverFlow = !showCoverFlow),
        ),
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '刷新推荐',
          onPressed: _refresh,
        ),
      ],
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.appBarInset + 4;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          return SpringSwap(
            resizes: false,
            fadeThrough: true,
            child: failed
                ? Center(
                    key: const ValueKey('home-error'),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 12,
                        children: [
                          Text(
                            '推荐内容暂时无法加载',
                            textAlign: TextAlign.center,
                            style: AppTextStyle.subheadline.of(innerContext),
                          ),
                          TonalButton(
                            label: '重试',
                            glyph: AppGlyphs.refresh,
                            onPressed: _refresh,
                          ),
                        ],
                      ),
                    ),
                  )
                : SpringSwap(
                    key: const ValueKey('home-content'),
                    resizes: false,
                    fadeThrough: true,
                    duration: const Duration(milliseconds: 320),
                    child: showCoverFlow
                        ? Padding(
                            key: const ValueKey('home_cover_flow'),
                            padding: EdgeInsets.only(top: topPad),
                            child: CoverFlowView(
                              items: [
                                for (final p in playlists)
                                  CoverFlowItemData(
                                    id: '${p.id}',
                                    title: p.name,
                                    subtitle: p.subtitle,
                                    coverUrl: p.resizedCover(512),
                                  ),
                              ],
                              bottomInset: bottomPad,
                              onOpen: (item) {
                                final pid = int.tryParse(item.id);
                                final matched = playlists
                                    .where((p) => p.id == pid)
                                    .firstOrNull;
                                if (matched != null) {
                                  Navigator.of(innerContext).push(
                                    CollectionRoute<void>(
                                      builder: (_) => CollectionDetailPage(
                                        initialTitle: matched.name,
                                        initialCoverUrl: matched.coverUrl,
                                        playlistId: matched.id,
                                      ),
                                    ),
                                  );
                                }
                              },
                              onPlay: (item) async {
                                final pid = int.tryParse(item.id);
                                if (pid == null) return;
                                await playShelfPlaylist(
                                  innerContext,
                                  ref.read(playerControllerProvider.notifier),
                                  pid,
                                );
                              },
                            ),
                          )
                        : RefreshScrollView(
                            key: const ValueKey('home_shelves'),
                            controller: _scrollController,
                            padding: EdgeInsets.only(
                              top: topPad,
                              bottom: bottomPad,
                            ),
                            semanticChildCount: 4,
                            bounces: true,
                            glyph: MusicGlyphs.musicNote,
                            onRefresh: _refresh,
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverPadding(
                                  padding: EdgeInsets.fromLTRB(
                                    hPad,
                                    2,
                                    hPad,
                                    0,
                                  ),
                                  sliver: SliverToBoxAdapter(
                                    child: _FeaturedFlowingHeroCard(
                                      songs: tracks,
                                      loading:
                                          songs.isLoading && tracks.isEmpty,
                                      isLoggedIn: loggedIn,
                                    ),
                                  ),
                                ),

                                // 1. Recommended Playlists Shelf (with OpenContainer.zoom!)
                                SliverPadding(
                                  padding: EdgeInsets.fromLTRB(
                                    hPad,
                                    17,
                                    hPad,
                                    10,
                                  ),
                                  sliver: SliverToBoxAdapter(
                                    child: _ShelfHeading(title: '甄选歌单'),
                                  ),
                                ),
                                SliverToBoxAdapter(
                                  child: _PlaylistSection(
                                    state: lists,
                                    inset: hPad,
                                    retry: () => ref.invalidate(
                                      recommendedPlaylistsProvider,
                                    ),
                                  ),
                                ),

                                // 2. Multi-column Paged Song Recommendations
                                if (tracks.isNotEmpty || !songs.hasValue) ...[
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(
                                      hPad,
                                      12,
                                      hPad,
                                      7,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: _ShelfHeading(
                                              title: loggedIn
                                                  ? '每日歌曲推荐'
                                                  : '热门新歌',
                                            ),
                                          ),
                                          TonalButton(
                                            size: TonalButtonSize.compact,
                                            glyph: MusicGlyphs.play,
                                            label: '播放全部',
                                            onPressed: tracks.isEmpty
                                                ? null
                                                : () {
                                                    ref
                                                        .read(
                                                          playerControllerProvider
                                                              .notifier,
                                                        )
                                                        .playQueue(tracks);
                                                  },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  SliverToBoxAdapter(
                                    child: SpringSwap(
                                      resizes: false,
                                      child: tracks.isEmpty
                                          ? _PendingSongs(
                                              inset: hPad,
                                              retry: songs.hasError
                                                  ? () => ref.invalidate(_songs)
                                                  : null,
                                            )
                                          : _HorizontalSongColumnsShelf(
                                              tracks: tracks,
                                              horizontalInset: hPad,
                                            ),
                                    ),
                                  ),
                                ],

                                // 3. Official Charts Shelf
                                if (toplists.isNotEmpty ||
                                    !charts.hasValue) ...[
                                  SliverPadding(
                                    padding: EdgeInsets.fromLTRB(
                                      hPad,
                                      24,
                                      hPad,
                                      12,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: const _ShelfHeading(
                                        title: '官方排行榜',
                                      ),
                                    ),
                                  ),
                                  SliverToBoxAdapter(
                                    child: _PlaylistSection(
                                      state: charts,
                                      inset: hPad,
                                      retry: () => ref.invalidate(_charts),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
          );
        },
      ),
    );
  }
}

/// The placeholder and live shelf share the same sizing rule. A slow
/// response must not move a song the listener is already pressing.
class _PlaylistSection extends StatelessWidget {
  const _PlaylistSection({
    required this.state,
    required this.inset,
    required this.retry,
  });
  final AsyncValue<List<PlaylistSummary>> state;
  final double inset;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) {
    return PlaylistShelf(
      items: state.value ?? const <PlaylistSummary>[],
      inset: inset,
      placeholder: const _Placeholder(radius: FlowRadius.album),
      empty: state.hasError
          ? Center(
              child: TonalButton(
                label: '重新加载',
                glyph: AppGlyphs.refresh,
                onPressed: retry,
              ),
            )
          : state.hasValue
          ? const Center(child: Text('暂无歌单'))
          : null,
    );
  }
}

double _songsHeight(BuildContext context) =>
    math.max(168.0, MediaQuery.textScalerOf(context).scale(40) * 3 + 48);

class _PendingSongs extends StatelessWidget {
  const _PendingSongs({required this.inset, this.retry});
  final double inset;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _songsHeight(context),
    child: retry != null
        ? Center(
            child: TonalButton(
              label: '重新加载',
              glyph: AppGlyphs.refresh,
              onPressed: retry,
            ),
          )
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: inset + FlowGeometry.rowInset,
            ),
            child: Column(
              children: [
                for (final width in [.43, .55, .32])
                  Expanded(
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: FlowGeometry.thumb,
                          child: _Placeholder(radius: FlowRadius.thumbnail),
                        ),
                        const SizedBox(width: FlowGeometry.gap),
                        Expanded(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: width,
                            child: const SizedBox(
                              height: 10,
                              child: _Placeholder(radius: 5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.radius});
  final double radius;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: context.colorScheme.onSurface.withValues(alpha: .062),
      shape: AppShape.all(radius),
    ),
  );
}

class _ShelfHeading extends StatelessWidget {
  const _ShelfHeading({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) =>
      Text(title, style: AppTextStyle.title3.of(context, emphasized: true));
}

class _FeaturedFlowingHeroCard extends ConsumerStatefulWidget {
  const _FeaturedFlowingHeroCard({
    required this.songs,
    required this.loading,
    required this.isLoggedIn,
  });

  final List<Track> songs;
  final bool isLoggedIn, loading;

  @override
  ConsumerState<_FeaturedFlowingHeroCard> createState() =>
      _FeaturedFlowingHeroCardState();
}

class _FeaturedFlowingHeroCardState
    extends ConsumerState<_FeaturedFlowingHeroCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active =
        ref.watch(playerControllerProvider.select((s) => s.isPlaying)) &&
        !MediaQuery.disableAnimationsOf(context);
    if (active != _sheen.isAnimating) {
      if (active) {
        _sheen.repeat();
      } else {
        _sheen.stop();
      }
    }
    final firstSong = widget.songs.firstOrNull;
    final theme = context.colorScheme;
    final primary = theme.primary;
    final ink = theme.onSurface;
    final base = theme.brightness == Brightness.dark
        ? const Color(0xFF23262C)
        : theme.surfaceContainer;

    return LiftedPress(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _RadioTint(_sheen, base, primary, ink),
              ),
            ),
          ),
          PressSurface(
            fill: Colors.transparent,
            shape: AppShape.all(FlowRadius.card),
            inkColor: const Color(0x45FFFFFF),
            onPressed: widget.songs.isEmpty
                ? null
                : () {
                    ref
                        .read(playerControllerProvider.notifier)
                        .playQueue(widget.songs);
                  },
            child: LayoutBuilder(
              builder: (context, box) {
                final spread = Curves.easeInOut.transform(
                  ((box.maxWidth - 435) / 255).clamp(0.0, 1.0),
                );
                final side = math.min(110.0 + 10 * spread, box.maxWidth * .268);
                final scale = MediaQuery.textScalerOf(context).scale(1);
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                GlyphIcon(
                                  MusicGlyphs.musicNote,
                                  size: 16,
                                  color: ink,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    widget.isLoggedIn ? '每日 6:00 更新' : '流光精选',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink.withValues(alpha: .88),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(height: math.max(10.0, 18 / scale)),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.isLoggedIn ? '今日推荐' : '今日热歌',
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 27 + 4 * spread,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            ChangingText(
                              firstSong != null
                                  ? '${firstSong.artistNames} 等 ${widget.songs.length} 首'
                                  : (widget.loading ? '正在获取歌曲…' : '暂无推荐'),
                              style: TextStyle(
                                color: ink.withValues(alpha: .73),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      _FeaturedRecords(
                        key: const ValueKey('featured-records'),
                        songs: widget.songs,
                        side: side,
                        spread: spread,
                        sheen: _sheen,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Extra space reveals the next two tracks of the same set. They remain
/// inside the card's touch target, including the shadow and floating motion.
class _FeaturedRecords extends StatelessWidget {
  const _FeaturedRecords({
    super.key,
    required this.songs,
    required this.side,
    required this.spread,
    required this.sheen,
  });
  final List<Track> songs;
  final double side, spread;
  final Animation<double> sheen;

  @override
  Widget build(BuildContext context) {
    final theme = context.colorScheme;
    // Leave room for the two trailing records on a wide display. The
    // label beside them must not jump when their covers arrive.
    final depth = songs.isEmpty ? 2 : math.min(2, songs.length - 1);
    final step = side * .70 * spread;
    return SizedBox(
      width: side + 2 * step,
      height: side,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (int i = depth; i >= 0; i--)
            if (i == 0 || spread > .001)
              Positioned(
                key: ValueKey(i),
                right: i * step,
                top: 0,
                bottom: 0,
                width: side,
                child: ExcludeSemantics(
                  child: Fade.content(
                    opacity: i == 0 ? 1 : spread,
                    child: AnimatedBuilder(
                      animation: sheen,
                      builder: (context, child) {
                        final phase = sheen.value * 2 * math.pi + i * 1.26;
                        return Transform.translate(
                          offset: Offset(0, math.sin(phase) * 1.9),
                          child: Transform.rotate(
                            angle: .078 - i * .094 + .018 * math.sin(phase),
                            child: Transform.scale(
                              scale: 1 - i * .065,
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: AppShape.all(FlowRadius.row),
                          shadows: const [
                            BoxShadow(
                              color: Color(0x37000000),
                              offset: Offset(-2, 5),
                              blurRadius: 13,
                            ),
                          ],
                        ),
                        child: ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(FlowRadius.row),
                          child: MusicArtwork.network(
                            songs.isEmpty
                                ? null
                                : songs[i].resizedCover(i == 0 ? 512 : 256),
                            width: side,
                            height: side,
                            placeholder: ColoredBox(
                              color: Color.lerp(
                                theme.surfaceContainer,
                                theme.primary,
                                .14 + i * .06,
                              )!,
                              child: Center(
                                child: GlyphIcon(
                                  MusicGlyphs.musicNote,
                                  size: 34,
                                  color: theme.primary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          Positioned(
            right: -4,
            bottom: -4,
            child: Plate(
              radius: null,
              padding: const EdgeInsets.all(10),
              child: GlyphIcon(
                MusicGlyphs.play,
                size: 17,
                color: theme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The sheen animates only the background picture. Text, artwork and the
/// refractive play button keep their own layers.
class _RadioTint extends CustomPainter {
  _RadioTint(this.motion, this.base, this.primary, this.ink)
    : super(repaint: motion);
  final Animation<double> motion;
  final Color base, primary, ink;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final angle = motion.value * math.pi * 2;
    final heading = Alignment(math.cos(angle), math.sin(angle));
    final rect = Offset.zero & size;
    final shape = AppShape.all(FlowRadius.card).getOuterPath(rect);
    final gradient = LinearGradient(
      begin: heading,
      end: -heading,
      colors: [
        Color.lerp(base, primary, .08)!,
        Color.lerp(base, primary, .025)!,
        base,
      ],
    );
    canvas.drawPath(shape, Paint()..shader = gradient.createShader(rect));
    // Keep the color close to the sleeve. The left side carries small text.
    final center = Offset(
      size.width - size.height * .53 + math.cos(angle) * 9,
      size.height * (.43 + .09 * math.sin(angle)),
    );
    final shine = RadialGradient(
      colors: [
        primary.withValues(alpha: .21),
        primary.withValues(alpha: .075),
        primary.withValues(alpha: 0),
      ],
      stops: const [0, .57, 1],
    );
    canvas.drawPath(
      shape,
      Paint()
        ..shader = shine.createShader(
          Rect.fromCircle(center: center, radius: size.height * 1.6),
        ),
    );
    canvas.drawPath(
      shape,
      Paint()
        ..color = ink.withValues(alpha: .085)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
  }

  @override
  bool shouldRepaint(_RadioTint old) =>
      old.motion != motion ||
      old.base != base ||
      old.primary != primary ||
      old.ink != ink;
}

class _HorizontalSongColumnsShelf extends ConsumerWidget {
  const _HorizontalSongColumnsShelf({
    required this.tracks,
    required this.horizontalInset,
  });

  final List<Track> tracks;
  final double horizontalInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const rowsPerColumn = 3;
    final columnCount = (tracks.length / rowsPerColumn).ceil();
    final playback = ref.watch(libraryPresentationProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return LayoutBuilder(
      builder: (context, box) => ShelfColumns(
        width: box.maxWidth - horizontalInset * 2,
        count: columnCount,
        ideal: 336,
        minimumColumns: 1,
        maximum: 504,
        builder: (context, columnWidth) => SizedBox(
          height: _songsHeight(context),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalInset),
            child: ListView.separated(
              padding: EdgeInsets.zero,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: columnCount,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: FlowGeometry.columnGap),
              itemBuilder: (context, colIdx) {
                final start = colIdx * rowsPerColumn;
                final end = math.min(start + rowsPerColumn, tracks.length);
                return SizedBox(
                  width: columnWidth,
                  child: Column(
                    children: [
                      for (int i = start; i < end; i++)
                        _CompactOpticalSongRow(
                          track: tracks[i],
                          isCurrent: playback.currentTrack?.id == tracks[i].id,
                          isLiked: playback.isLiked(tracks[i]),
                          onPlay: () => controller.selectTrack(tracks, i),
                          onLike: () => controller.toggleLike(tracks[i]),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactOpticalSongRow extends StatelessWidget {
  const _CompactOpticalSongRow({
    required this.track,
    required this.isCurrent,
    required this.isLiked,
    required this.onPlay,
    required this.onLike,
  });

  final Track track;
  final bool isCurrent;
  final bool isLiked;
  final VoidCallback onPlay;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return PressSurface(
      fill: isCurrent
          ? colorScheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      shape: AppShape.all(FlowRadius.row),
      onPressed: onPlay,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: FlowGeometry.rowInset,
          horizontal: FlowGeometry.rowInset,
        ),
        child: Row(
          children: [
            TrackArtwork(track: track, current: isCurrent),
            const SizedBox(width: FlowGeometry.gap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.subheadline
                        .of(context, emphasized: true)
                        .copyWith(
                          color: isCurrent
                              ? Color.lerp(
                                  colorScheme.onSurface,
                                  colorScheme.primary,
                                  .50,
                                )
                              : null,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artistNames,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            LiftedPress(
              child: PressSurface(
                fill: Colors.transparent,
                shape: AppShape.circle,
                onPressed: onLike,
                child: SizedBox(
                  width: FlowGeometry.thumb,
                  height: FlowGeometry.thumb,
                  child: Center(
                    child: ChangingGlyph(
                      isLiked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
                      size: 17,
                      color: isLiked
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
