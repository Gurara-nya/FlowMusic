import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/artwork_palette.dart';
import '../../design_system/cover_flow_view.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/glass_surface.dart';
import '../player/now_playing_page.dart';
import '../shell/glass_chrome.dart';

/// Artwork-tinted Playlist / Album / Local-Collection detail page.
/// Supports:
/// - Dominant cover color ambient backdrop (matching Coda's album/playlist pages)
/// - In-collection track search filter
/// - Automatic or 1-tap toggleable **3D Cover Flow with floor reflection**!
class CollectionDetailPage extends ConsumerStatefulWidget {
  const CollectionDetailPage({
    super.key,
    required this.initialTitle,
    this.initialCoverUrl,
    this.playlistId,
    this.albumId,
    this.preloadedDetail,
  });

  final String initialTitle;
  final String? initialCoverUrl;
  final int? playlistId;
  final int? albumId;
  final CollectionDetailData? preloadedDetail;

  static Future<void> openPlaylist(
    BuildContext context,
    PlaylistSummary playlist,
  ) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailPage(
          initialTitle: playlist.name,
          initialCoverUrl: playlist.coverUrl,
          playlistId: playlist.id,
        ),
      ),
    );
  }

  static Future<void> openAlbum(BuildContext context, AlbumRef album) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailPage(
          initialTitle: album.name,
          initialCoverUrl: album.coverUrl,
          albumId: album.id,
        ),
      ),
    );
  }

  static Future<void> openPreloaded(
    BuildContext context,
    CollectionDetailData detail,
  ) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailPage(
          initialTitle: detail.title,
          initialCoverUrl: detail.coverUrl,
          preloadedDetail: detail,
        ),
      ),
    );
  }

  @override
  ConsumerState<CollectionDetailPage> createState() =>
      _CollectionDetailPageState();
}

class _CollectionDetailPageState extends ConsumerState<CollectionDetailPage> {
  CollectionDetailData? _detail;
  bool _loading = true;
  String? _error;
  ArtworkColors _palette = ArtworkColors.fallback;
  String _filterQuery = '';
  bool? _manualCoverFlowOverride;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    if (widget.preloadedDetail != null) {
      _detail = widget.preloadedDetail;
      _loading = false;
      _extractPalette(_detail!.coverUrl);
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final client = ref.read(neteaseClientProvider);
      CollectionDetailData loaded;
      if (widget.albumId != null) {
        loaded = await client.fetchAlbumDetail(widget.albumId!);
      } else {
        loaded = await client.fetchPlaylistDetail(widget.playlistId!);
      }
      if (!mounted) return;
      setState(() {
        _detail = loaded;
        _loading = false;
      });
      _extractPalette(loaded.coverUrl ?? widget.initialCoverUrl);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _extractPalette(String? coverUrl) async {
    final res = await ArtworkPaletteExtractor.resolve(coverUrl);
    if (!mounted) return;
    setState(() {
      _palette = res.colors;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isWideDesktop = size.width >= FlowTheme.compactBreakpoint;
    final isMobileLandscape = !isWideDesktop && size.width > size.height;
    final autoLandscapeCf = ref.watch(
      appSettingsProvider.select((s) => s.autoLandscapeCoverFlow),
    );
    final showCoverFlow =
        _manualCoverFlowOverride ?? (isMobileLandscape && autoLandscapeCf);

    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final detail = _detail;
    final filteredTracks = detail == null
        ? const <Track>[]
        : (_filterQuery.trim().isEmpty
              ? detail.tracks
              : detail.tracks.where((t) {
                  final q = _filterQuery.toLowerCase();
                  return t.name.toLowerCase().contains(q) ||
                      t.artistNames.toLowerCase().contains(q) ||
                      t.album.name.toLowerCase().contains(q);
                }).toList());

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Ambient cover-tinted backdrop
          AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.42, 1.0],
                colors: [
                  _palette.primary.withValues(alpha: isDark ? 0.62 : 0.34),
                  _palette.secondary.withValues(alpha: isDark ? 0.32 : 0.12),
                  Theme.of(context).scaffoldBackgroundColor,
                ],
              ),
            ),
          ),

          if (_loading)
            const Center(
              child: CircularProgressIndicator(color: FlowTheme.accent),
            )
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('加载失败：$_error', textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _loadData,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          else if (showCoverFlow && detail != null)
            CoverFlowView(
              items: [
                for (final t in detail.tracks)
                  CoverFlowItemData(
                    id: '${t.id}',
                    title: t.name,
                    subtitle: '${t.artistNames} · ${t.album.name}',
                    coverUrl: t.resizedCover(512),
                  ),
              ],
              bottomInset: playback.hasTrack ? 86 : 28,
              onOpen: (item) {
                final idx = detail.tracks.indexWhere(
                  (t) => '${t.id}' == item.id,
                );
                if (idx >= 0) {
                  controller.playQueue(detail.tracks, initialIndex: idx);
                  NowPlayingPage.present(context);
                }
              },
              onPlay: (item) {
                final idx = detail.tracks.indexWhere(
                  (t) => '${t.id}' == item.id,
                );
                if (idx >= 0) {
                  controller.playQueue(detail.tracks, initialIndex: idx);
                }
              },
            )
          else if (detail != null)
            _buildStandardListBody(
              context: context,
              detail: detail,
              filteredTracks: filteredTracks,
              playback: playback,
              controller: controller,
              isWideDesktop: isWideDesktop,
            ),

          // Top Floating Glass Navigation Chrome (Back + Cover Flow toggle)
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: [
                    FloatingGlassCircleButton(
                      icon: Icons.arrow_back_ios_new_rounded,
                      diameter: 40,
                      iconSize: 18,
                      tooltip: '返回',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    if (detail != null && detail.tracks.isNotEmpty)
                      FloatingGlassCircleButton(
                        icon: showCoverFlow
                            ? Icons.format_list_bulleted_rounded
                            : Icons.view_carousel_rounded,
                        diameter: 40,
                        iconSize: 19,
                        iconColor: showCoverFlow ? FlowTheme.accent : null,
                        tooltip: showCoverFlow ? '切换到列表' : '切换到 3D 封面流',
                        onTap: () {
                          setState(() {
                            _manualCoverFlowOverride = !showCoverFlow;
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Floating Mini-Player or Desktop Bar at bottom
          if (playback.hasTrack)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isWideDesktop ? 24 : 14,
                    0,
                    isWideDesktop ? 24 : 14,
                    10,
                  ),
                  child: isWideDesktop
                      ? const DesktopFloatingPlayerBar()
                      : const FloatingMiniPlayerCapsule(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStandardListBody({
    required BuildContext context,
    required CollectionDetailData detail,
    required List<Track> filteredTracks,
    required PlaybackState playback,
    required PlayerController controller,
    required bool isWideDesktop,
  }) {
    final hPad = isWideDesktop ? 32.0 : 18.0;
    final cover = detail.resizedCover(420);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 68, hPad, 18),
          sliver: SliverToBoxAdapter(
            child: isWideDesktop
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      _heroArtwork(cover, 200),
                      const SizedBox(width: 26),
                      Expanded(
                        child: _heroMetadataAndActions(
                          context,
                          detail,
                          controller,
                          centered: false,
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      _heroArtwork(cover, 196),
                      const SizedBox(height: 18),
                      _heroMetadataAndActions(
                        context,
                        detail,
                        controller,
                        centered: true,
                      ),
                    ],
                  ),
          ),
        ),

        // Inline search filter within playlist/album
        if (detail.tracks.length > 6)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
            sliver: SliverToBoxAdapter(
              child: GlassSurface(
                borderRadius: BorderRadius.circular(14),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  onChanged: (v) => setState(() => _filterQuery = v),
                  decoration: const InputDecoration(
                    icon: Icon(Icons.search_rounded, size: 18),
                    hintText: '在歌单中查找歌曲或歌手…',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ),
          ),

        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            hPad - 6,
            4,
            hPad - 6,
            playback.hasTrack ? 96 : 32,
          ),
          sliver: SliverList.builder(
            itemCount: filteredTracks.length,
            itemBuilder: (context, index) {
              final track = filteredTracks[index];
              final isCurrent = playback.currentTrack?.id == track.id;
              final liked = playback.isLiked(track);
              final trackCover = track.resizedCover(128);

              return ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${index + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isCurrent
                              ? FlowTheme.accent
                              : Theme.of(context).textTheme.bodySmall?.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: (trackCover != null && trackCover.isNotEmpty)
                          ? Image.network(
                              trackCover,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              color: Colors.white12,
                            ),
                    ),
                  ],
                ),
                title: Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isCurrent ? FlowTheme.accent : null,
                  ),
                ),
                subtitle: Text(
                  '${track.artistNames} · ${track.album.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => controller.toggleLike(track),
                      icon: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 18,
                        color: liked ? FlowTheme.accent : null,
                      ),
                    ),
                    Text(
                      track.formattedDuration,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                onTap: () {
                  final fullIndex = detail.tracks.indexWhere(
                    (t) => t.id == track.id,
                  );
                  controller.playQueue(
                    detail.tracks,
                    initialIndex: fullIndex >= 0 ? fullIndex : 0,
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _heroArtwork(String? cover, double side) {
    return Container(
      width: side,
      height: side,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FlowTheme.radiusCover),
        child: (cover != null && cover.isNotEmpty)
            ? Image.network(cover, fit: BoxFit.cover)
            : Container(
                color: _palette.primary,
                child: const Icon(
                  Icons.favorite_rounded,
                  color: Colors.white,
                  size: 64,
                ),
              ),
      ),
    );
  }

  Widget _heroMetadataAndActions(
    BuildContext context,
    CollectionDetailData detail,
    PlayerController controller, {
    required bool centered,
  }) {
    return Column(
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          detail.title,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          detail.subtitle,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (detail.description != null && detail.description!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            detail.description!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment:
              centered ? MainAxisAlignment.center : MainAxisAlignment.start,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: FlowTheme.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                shape: const StadiumBorder(),
              ),
              onPressed: detail.tracks.isEmpty
                  ? null
                  : () => controller.playQueue(detail.tracks),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text(
                '播放全部',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                shape: const StadiumBorder(),
              ),
              onPressed: detail.tracks.isEmpty
                  ? null
                  : () => controller.playQueue(detail.tracks, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded, size: 18),
              label: const Text('随机播放'),
            ),
          ],
        ),
      ],
    );
  }
}
