import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/fluid_artwork_background.dart';
import '../../design_system/glass_surface.dart';
import 'karaoke_lyrics_view.dart';

enum _RightPaneTab { lyrics, comments, queue }

/// Full-screen Fluid Artwork Now Playing page.
/// Adapts smoothly across:
/// - Android Portrait: Single-column view with fluid Cover <-> Lyrics/Comments/Queue toggle
/// - Android Landscape & Windows Desktop: Split 2-column canvas (Left Cover & Transport, Right Karaoke Lyrics / Comments / Queue)
class NowPlayingPage extends ConsumerStatefulWidget {
  const NowPlayingPage({super.key});

  static Future<void> present(BuildContext context) {
    return Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: FlowTheme.modalDuration,
        reverseTransitionDuration: const Duration(milliseconds: 340),
        pageBuilder: (context, animation, secondaryAnimation) {
          return const NowPlayingPage();
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: FlowTheme.fluidCurve,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.08),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  ConsumerState<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends ConsumerState<NowPlayingPage> {
  _RightPaneTab _paneTab = _RightPaneTab.lyrics;
  bool _portraitShowSidePane = false;
  double? _dragSliderValue;

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack;

    if (track == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: FloatingGlassCircleButton(
            icon: Icons.close_rounded,
            forceDark: true,
            iconColor: Colors.white,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 650) {
            Navigator.of(context).maybePop();
          }
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // GPU Fluid Shader Artwork Background
            FluidArtworkBackground(
              artworkUrl: track.resizedCover(512),
              playing: playback.isPlaying,
              forceDark: true,
            ),

            // Subtle vignette for guaranteed white lyric contrast
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.black.withValues(alpha: 0.06),
                      Colors.black.withValues(alpha: 0.28),
                    ],
                  ),
                ),
              ),
            ),

            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isSplitLayout =
                      constraints.maxWidth >=
                          FlowTheme.widePlayerSplitBreakpoint ||
                      constraints.maxWidth > constraints.maxHeight;

                  if (isSplitLayout) {
                    return _buildSplitLandscapeOrDesktop(
                      context: context,
                      constraints: constraints,
                      playback: playback,
                      controller: controller,
                      track: track,
                    );
                  }
                  return _buildPortraitLayout(
                    context: context,
                    constraints: constraints,
                    playback: playback,
                    controller: controller,
                    track: track,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPortraitLayout({
    required BuildContext context,
    required BoxConstraints constraints,
    required PlaybackState playback,
    required PlayerController controller,
    required Track track,
  }) {
    final coverSize = (constraints.maxWidth - 56).clamp(180.0, 360.0);

    return Column(
      children: [
        // Top grabber & dismiss header
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
          child: Row(
            children: [
              FloatingGlassCircleButton(
                icon: Icons.keyboard_arrow_down_rounded,
                diameter: 38,
                iconSize: 24,
                forceDark: true,
                iconColor: Colors.white,
                tooltip: '收起',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 12),
              if (_portraitShowSidePane)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _portraitShowSidePane = false),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: _buildCoverImage(track, 38),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                track.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                track.artistNames,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                const Spacer(),
              _buildQualityBadgeMenu(playback, controller),
            ],
          ),
        ),

        // Center content: either Big Cover or Full-Height Lyrics/Comments/Queue
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: FlowTheme.fluidCurve,
            child: _portraitShowSidePane
                ? _buildRightPaneContent(playback, controller, compact: true)
                : Padding(
                    key: const ValueKey('portrait_cover_view'),
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              _paneTab = _RightPaneTab.lyrics;
                              _portraitShowSidePane = true;
                            });
                          },
                          child: AnimatedScale(
                            scale: playback.isPlaying ? 1.0 : 0.88,
                            duration: const Duration(milliseconds: 420),
                            curve: FlowTheme.fluidCurve,
                            child: Container(
                              width: coverSize,
                              height: coverSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: playback.isPlaying ? 0.44 : 0.24,
                                    ),
                                    blurRadius: playback.isPlaying ? 40 : 20,
                                    offset: const Offset(0, 18),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(24),
                                child: _buildCoverImage(track, coverSize),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                        _buildTitleAndLikeRow(track, playback, controller),
                      ],
                    ),
                  ),
          ),
        ),

        // Error banner if VIP/unavailable
        if (playback.errorMessage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text(
              playback.errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFFB4AB),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),

        // Scrubber + Transport + Bottom Mode Pills
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
          child: Column(
            children: [
              _buildScrubber(playback, controller),
              const SizedBox(height: 8),
              _buildTransportRow(playback, controller, iconScale: 1.0),
              const SizedBox(height: 14),
              _buildPortraitBottomModeBar(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSplitLandscapeOrDesktop({
    required BuildContext context,
    required BoxConstraints constraints,
    required PlaybackState playback,
    required PlayerController controller,
    required Track track,
  }) {
    final isTightLandscape = constraints.maxHeight < 480;
    final maxCover = isTightLandscape
        ? (constraints.maxHeight * 0.42).clamp(110.0, 200.0)
        : (constraints.maxHeight * 0.46).clamp(180.0, 340.0);

    return Column(
      children: [
        // Top header bar
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 4),
          child: Row(
            children: [
              FloatingGlassCircleButton(
                icon: Icons.keyboard_arrow_down_rounded,
                diameter: 38,
                iconSize: 22,
                forceDark: true,
                iconColor: Colors.white,
                tooltip: '收起播放页',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              const Spacer(),
              _buildPaneSegmentedCapsule(),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              // Left Column: Cover + Track Info + Scrubber + Transport + Volume
              Expanded(
                flex: 46,
                child: Center(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: constraints.maxWidth > 1000 ? 48 : 24,
                      vertical: 8,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedScale(
                            scale: playback.isPlaying ? 1.0 : 0.90,
                            duration: const Duration(milliseconds: 420),
                            curve: FlowTheme.fluidCurve,
                            child: Container(
                              width: maxCover,
                              height: maxCover,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.42),
                                    blurRadius: 36,
                                    offset: const Offset(0, 16),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(22),
                                child: _buildCoverImage(track, maxCover),
                              ),
                            ),
                          ),
                          SizedBox(height: isTightLandscape ? 12 : 22),
                          _buildTitleAndLikeRow(track, playback, controller),
                          if (playback.errorMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                playback.errorMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFFFB4AB),
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          SizedBox(height: isTightLandscape ? 8 : 14),
                          _buildScrubber(playback, controller),
                          SizedBox(height: isTightLandscape ? 4 : 10),
                          _buildTransportRow(
                            playback,
                            controller,
                            iconScale: isTightLandscape ? 0.88 : 1.0,
                          ),
                          if (!isTightLandscape) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Icon(
                                  Icons.volume_down_rounded,
                                  size: 18,
                                  color: Colors.white.withValues(alpha: 0.65),
                                ),
                                Expanded(
                                  child: Slider(
                                    value: playback.volume,
                                    onChanged: controller.setVolume,
                                  ),
                                ),
                                _buildQualityBadgeMenu(playback, controller),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Right Column: Synchronized Karaoke Lyrics / Hot Comments / Queue
              Expanded(
                flex: 54,
                child: _buildRightPaneContent(
                  playback,
                  controller,
                  compact: isTightLandscape,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTitleAndLikeRow(
    Track track,
    PlaybackState playback,
    PlayerController controller,
  ) {
    final liked = playback.isLiked(track);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${track.artistNames} · ${track.album.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        FloatingGlassCircleButton(
          icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          diameter: 40,
          iconSize: 20,
          forceDark: true,
          iconColor: liked ? FlowTheme.accentSoft : Colors.white,
          tooltip: liked ? '取消喜欢' : '喜欢',
          onTap: () => controller.toggleLike(track),
        ),
      ],
    );
  }

  Widget _buildScrubber(PlaybackState playback, PlayerController controller) {
    final totalMs = playback.duration.inMilliseconds;
    final currentRatio = _dragSliderValue ?? playback.progressRatio;
    final shownMs = (currentRatio * totalMs).round();

    return Column(
      children: [
        SliderTheme(
          data: Theme.of(context).sliderTheme.copyWith(
            trackHeight: 4.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: currentRatio.clamp(0.0, 1.0),
            onChanged: (v) => setState(() => _dragSliderValue = v),
            onChangeEnd: (v) {
              setState(() => _dragSliderValue = null);
              if (totalMs > 0) {
                controller.seek(Duration(milliseconds: (v * totalMs).round()));
              }
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Text(
                _formatMs(shownMs),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              if (playback.streamInfo?.isTrial == true)
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: FlowTheme.accent.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '试听片段',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Text(
                _formatMs(totalMs),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTransportRow(
    PlaybackState playback,
    PlayerController controller, {
    required double iconScale,
  }) {
    final modeIcon = switch (playback.repeatMode) {
      PlaybackRepeatMode.loopAll => Icons.repeat_rounded,
      PlaybackRepeatMode.repeatOne => Icons.repeat_one_rounded,
      PlaybackRepeatMode.shuffle => Icons.shuffle_rounded,
    };

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          tooltip: playback.repeatMode.label,
          onPressed: controller.cycleRepeatMode,
          icon: Icon(
            modeIcon,
            size: 22 * iconScale,
            color: Colors.white.withValues(alpha: 0.80),
          ),
        ),
        IconButton(
          tooltip: '上一首',
          onPressed: controller.previous,
          icon: Icon(
            Icons.skip_previous_rounded,
            size: 38 * iconScale,
            color: Colors.white,
          ),
        ),
        GestureDetector(
          onTap: controller.togglePlayPause,
          child: GlassSurface(
            borderRadius: BorderRadius.circular(999),
            interactive: true,
            enablePressDeformation: true,
            forceDark: true,
            tintColor: Colors.white.withValues(alpha: 0.22),
            child: SizedBox(
              width: 66 * iconScale,
              height: 66 * iconScale,
              child: Center(
                child: playback.isLoading
                    ? const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        playback.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 38 * iconScale,
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '下一首',
          onPressed: controller.next,
          icon: Icon(
            Icons.skip_next_rounded,
            size: 38 * iconScale,
            color: Colors.white,
          ),
        ),
        IconButton(
          tooltip: '播放队列',
          onPressed: () {
            setState(() {
              _paneTab = _RightPaneTab.queue;
              _portraitShowSidePane = true;
            });
          },
          icon: Icon(
            Icons.queue_music_rounded,
            size: 24 * iconScale,
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
      ],
    );
  }

  Widget _buildPortraitBottomModeBar() {
    Widget pill({
      required IconData icon,
      required String label,
      required bool active,
      required VoidCallback onTap,
    }) {
      return GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: FlowTheme.quickDuration,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? Colors.white.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: Colors.white),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        pill(
          icon: Icons.album_rounded,
          label: '封面',
          active: !_portraitShowSidePane,
          onTap: () => setState(() => _portraitShowSidePane = false),
        ),
        const SizedBox(width: 10),
        pill(
          icon: Icons.lyrics_rounded,
          label: '逐字歌词',
          active: _portraitShowSidePane && _paneTab == _RightPaneTab.lyrics,
          onTap: () => setState(() {
            _paneTab = _RightPaneTab.lyrics;
            _portraitShowSidePane = true;
          }),
        ),
        const SizedBox(width: 10),
        pill(
          icon: Icons.chat_bubble_outline_rounded,
          label: '评论',
          active: _portraitShowSidePane && _paneTab == _RightPaneTab.comments,
          onTap: () => setState(() {
            _paneTab = _RightPaneTab.comments;
            _portraitShowSidePane = true;
          }),
        ),
      ],
    );
  }

  Widget _buildPaneSegmentedCapsule() {
    Widget tabButton(_RightPaneTab tab, IconData icon, String label) {
      final selected = _paneTab == tab;
      return GestureDetector(
        onTap: () => setState(() => _paneTab = tab),
        child: AnimatedContainer(
          duration: FlowTheme.quickDuration,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? Colors.white.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      forceDark: true,
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tabButton(_RightPaneTab.lyrics, Icons.lyrics_rounded, '歌词'),
          tabButton(
            _RightPaneTab.comments,
            Icons.chat_bubble_outline_rounded,
            '热评',
          ),
          tabButton(_RightPaneTab.queue, Icons.queue_music_rounded, '队列'),
        ],
      ),
    );
  }

  Widget _buildQualityBadgeMenu(
    PlaybackState playback,
    PlayerController controller,
  ) {
    final badge = playback.streamInfo?.badgeText ?? '极高';
    return PopupMenuButton<AudioQualityLevel>(
      tooltip: '切换音质',
      color: const Color(0xFF202028),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: controller.switchQuality,
      itemBuilder: (context) => [
        for (final q in AudioQualityLevel.values.reversed)
          PopupMenuItem(
            value: q,
            child: Row(
              children: [
                Text(
                  q.label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  q.badge,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: GlassSurface(
        borderRadius: BorderRadius.circular(999),
        forceDark: true,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Text(
          badge,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildRightPaneContent(
    PlaybackState playback,
    PlayerController controller, {
    required bool compact,
  }) {
    return switch (_paneTab) {
      _RightPaneTab.lyrics => KaraokeLyricsView(
        key: const ValueKey('pane_lyrics'),
        compactAlignment: compact,
      ),
      _RightPaneTab.comments => _buildCommentsPane(playback),
      _RightPaneTab.queue => _buildQueuePane(playback, controller),
    };
  }

  Widget _buildCommentsPane(PlaybackState playback) {
    if (playback.isLoadingComments) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (playback.comments.isEmpty) {
      return Center(
        child: Text(
          '暂无热门评论',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
        ),
      );
    }
    return ListView.separated(
      key: const ValueKey('pane_comments'),
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 32),
      itemCount: playback.comments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final c = playback.comments[index];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: Colors.white24,
                    backgroundImage: c.avatarUrl != null
                        ? NetworkImage(c.avatarUrl!)
                        : null,
                    child: c.avatarUrl == null
                        ? const Icon(Icons.person, size: 15, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      c.userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.thumb_up_alt_outlined,
                    size: 13,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${c.likedCount}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                c.content,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 14,
                  height: 1.45,
                ),
              ),
              if (c.timeText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  c.timeText,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildQueuePane(PlaybackState playback, PlayerController controller) {
    return ListView.builder(
      key: const ValueKey('pane_queue'),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
      itemCount: playback.queue.length,
      itemBuilder: (context, index) {
        final item = playback.queue[index];
        final isCurrent = index == playback.currentIndex;
        return ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          tileColor: isCurrent ? Colors.white.withValues(alpha: 0.14) : null,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _buildCoverImage(item, 42),
          ),
          title: Text(
            item.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isCurrent ? FlowTheme.accentSoft : Colors.white,
              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
              fontSize: 14,
            ),
          ),
          subtitle: Text(
            item.artistNames,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.62),
              fontSize: 12,
            ),
          ),
          trailing: Text(
            item.formattedDuration,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.52),
              fontSize: 12,
            ),
          ),
          onTap: () => controller.jumpToIndex(index),
        );
      },
    );
  }

  Widget _buildCoverImage(Track track, double size) {
    final url = track.resizedCover(512);
    if (url == null || url.isEmpty) {
      return Container(
        width: size,
        height: size,
        color: const Color(0xFF282236),
        child: const Icon(Icons.music_note_rounded, color: Colors.white54),
      );
    }
    return Image.network(
      url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        width: size,
        height: size,
        color: const Color(0xFF282236),
        child: const Icon(Icons.music_note_rounded, color: Colors.white54),
      ),
    );
  }

  static String _formatMs(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 359999);
    final m = totalSec ~/ 60;
    final s = totalSec % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}
