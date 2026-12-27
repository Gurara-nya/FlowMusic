import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../app/routes.dart';
import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/artwork_palette.dart';
import '../../ui/ui.dart';
import '../../widgets/expandable_text_card.dart';
import '../../widgets/playlist_zoom_card.dart';
import '../../widgets/track_menu.dart';

enum _AnchorSection { albums, tracks }

/// Native Ximalaya creator / podcast host space (`主播主页`) with cover-tinted
/// ambient wash, collapsible biography, `PlaylistZoomCard` album grid, and
/// virtualized latest episodes list.
class AnchorDetailPage extends ConsumerStatefulWidget {
  const AnchorDetailPage({
    super.key,
    required this.initialAnchor,
  });

  final AnchorSummary initialAnchor;

  static Future<void> open(BuildContext context, AnchorSummary anchor) {
    if (anchor.uid <= 0) return Future.value();
    return pushFlowPage<void>(
      context,
      AnchorDetailPage(initialAnchor: anchor),
    );
  }

  @override
  ConsumerState<AnchorDetailPage> createState() => _AnchorDetailPageState();
}

class _AnchorDetailPageState extends ConsumerState<AnchorDetailPage> {
  AnchorDetailData? _data;
  bool _loading = true;
  String? _error;
  _AnchorSection _section = _AnchorSection.albums;
  ArtworkColors _palette = ArtworkColors.fallback;
  final _albumsScroll = PullDownController();
  final _tracksScroll = PullDownController();

  @override
  void initState() {
    super.initState();
    _extractPalette(widget.initialAnchor.resizedAvatar(512));
    _load();
  }

  @override
  void dispose() {
    _albumsScroll.dispose();
    _tracksScroll.dispose();
    super.dispose();
  }

  Future<void> _extractPalette(String? url) async {
    if (url == null || url.isEmpty) return;
    final res = await ArtworkPaletteExtractor.resolve(url);
    if (mounted) {
      setState(() => _palette = res.colors);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final provider = ref.read(
        musicProviderByIdProvider(MusicPlatformId.ximalaya),
      );
      final loaded = await provider.fetchAnchorDetail(widget.initialAnchor.uid);
      if (!mounted) return;
      setState(() {
        _data = loaded;
        _loading = false;
        if (loaded != null &&
            loaded.albums.isEmpty &&
            loaded.tracks.isNotEmpty) {
          _section = _AnchorSection.tracks;
        }
      });
      final avatar = loaded?.profile.resizedAvatar(512);
      if (avatar != null &&
          avatar != widget.initialAnchor.resizedAvatar(512)) {
        _extractPalette(avatar);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _data?.profile ?? widget.initialAnchor;
    final albums = _data?.albums ?? const <PlaylistSummary>[];
    final tracks = _data?.tracks ?? const <Track>[];
    final playback = ref.watch(libraryPresentationProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final cs = context.colorScheme;
    final isDark = cs.brightness == Brightness.dark;
    final hPad = context.listInsets.margin;

    return Scaffold(
      title: profile.nickname,
      isLoading: _loading && _data != null,
      iconActions: [
        IconButtonData(
          glyph: AppGlyphs.refresh,
          tooltip: '刷新',
          onPressed: _load,
        ),
      ],
      body: Builder(
        builder: (innerContext) {
          final topPad = innerContext.contentTopPadding;
          final bottomPad = BottomInsetScope.of(innerContext) + 28.0;

          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.42, 1.0],
                        colors: [
                          _palette.primary.withValues(
                            alpha: isDark ? 0.16 : 0.10,
                          ),
                          _palette.secondary.withValues(
                            alpha: isDark ? 0.06 : 0.04,
                          ),
                          SurfaceLevel.page.colorOf(cs).withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, topPad + 12, hPad, 12),
                    child: _buildAnchorHeader(
                      innerContext,
                      profile,
                      tracks,
                      controller,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
                    child: ChoiceBar<_AnchorSection>(
                      segments: [
                        (
                          _AnchorSection.albums,
                          albums.isEmpty ? '专辑' : '专辑 (${albums.length})',
                        ),
                        (
                          _AnchorSection.tracks,
                          tracks.isEmpty ? '最新声音' : '最新声音 (${tracks.length})',
                        ),
                      ],
                      value: _section,
                      onChanged: (next) => setState(() => _section = next),
                    ),
                  ),
                  Expanded(
                    child: _error != null && _data == null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 12,
                              children: [
                                Text('加载主播主页失败：$_error'),
                                TonalButton(label: '重试', onPressed: _load),
                              ],
                            ),
                          )
                        : _loading && _data == null
                        ? const Center(child: ActivityIndicator.page())
                        : PageStage(
                            index: _section.index,
                            itemCount: 2,
                            axis: Axis.horizontal,
                            retainDuringTransition: (_, entering) => !entering,
                            pageBuilder: (context, idx, _) => idx == 0
                                ? _buildAlbumsTab(
                                    innerContext,
                                    albums,
                                    hPad,
                                    bottomPad,
                                  )
                                : _buildTracksTab(
                                    innerContext,
                                    tracks,
                                    playback,
                                    controller,
                                    hPad,
                                    bottomPad,
                                  ),
                          ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAnchorHeader(
    BuildContext context,
    AnchorSummary profile,
    List<Track> tracks,
    PlayerController controller,
  ) {
    final cs = context.colorScheme;
    final avatar = profile.resizedAvatar(256);

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.card.colorOf(cs).withValues(alpha: 0.78),
        shape: AppShape.all(FlowRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipOval(
                  child: avatar != null && avatar.isNotEmpty
                      ? MusicArtwork.network(avatar, width: 64, height: 64)
                      : ColoredBox(
                          color: cs.primary.withValues(alpha: 0.16),
                          child: SizedBox(
                            width: 64,
                            height: 64,
                            child: Center(
                              child: GlyphIcon(
                                MusicGlyphs.user,
                                size: 28,
                                color: cs.primary,
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              profile.nickname,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.title3.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                          if (profile.isVerified || profile.anchorGrade > 0)
                            Container(
                              margin: const EdgeInsets.only(left: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: ShapeDecoration(
                                color: cs.primary.withValues(alpha: 0.15),
                                shape: AppShape.full,
                              ),
                              child: Text(
                                profile.anchorGrade > 0
                                    ? 'LV.${profile.anchorGrade}'
                                    : '认证主播',
                                style: AppTextStyle.caption2
                                    .of(context, emphasized: true)
                                    .copyWith(color: cs.primary),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        profile.statsLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (tracks.isNotEmpty)
                  TonalButton(
                    size: TonalButtonSize.compact,
                    glyph: MusicGlyphs.play,
                    label: '播放最新',
                    onPressed: () => controller.playQueue(tracks),
                  ),
              ],
            ),
            if (profile.description != null &&
                profile.description!.isNotEmpty) ...[
              const SizedBox(height: 12),
              ExpandableTextSection(
                text: profile.description!,
                collapsedMaxLines: 2,
                expandLabel: '展开主播介绍',
                collapseLabel: '收起主播介绍',
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAlbumsTab(
    BuildContext context,
    List<PlaylistSummary> albums,
    double hPad,
    double bottomPad,
  ) {
    if (albums.isEmpty) {
      return const Center(child: Text('暂无公开专辑'));
    }
    return SingleChildScrollView(
      controller: _albumsScroll,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(hPad, 6, hPad, bottomPad),
      child: PlaylistGrid(items: albums),
    );
  }

  Widget _buildTracksTab(
    BuildContext context,
    List<Track> tracks,
    PlaybackState playback,
    PlayerController controller,
    double hPad,
    double bottomPad,
  ) {
    if (tracks.isEmpty) {
      return const Center(child: Text('暂无公开声音'));
    }
    final cs = context.colorScheme;
    return CustomScrollView(
      controller: _tracksScroll,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 62.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final t = tracks[index];
              final isCurrent = playback.currentTrack == t;
              final metaParts = <String>[
                t.album.name,
                if (t.playCount > 0) '${formatCompactCount(t.playCount)}播放',
                if (t.publishedAt != null && t.publishedAt!.isNotEmpty)
                  t.publishedAt!,
              ];
              return TrackMenu(
                track: t,
                child: PressSurface(
                  fill: isCurrent
                      ? cs.primary.withValues(alpha: 0.10)
                      : Colors.transparent,
                  shape: AppShape.all(FlowRadius.row),
                  onPressed: () => controller.selectTrack(tracks, index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: FlowGeometry.rowInset,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        TrackArtwork(
                          track: t,
                          current: isCurrent,
                          side: FlowGeometry.thumb,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.subheadline
                                    .of(context, emphasized: true)
                                    .copyWith(
                                      color: isCurrent ? cs.primary : null,
                                    ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                metaParts.join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          t.formattedDuration,
                          style: AppTextStyle.caption1
                              .of(context)
                              .copyWith(
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [
                                  ui.FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }, childCount: tracks.length),
          ),
        ),
      ],
    );
  }
}
