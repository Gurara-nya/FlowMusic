import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/glass_surface.dart';
import '../player/now_playing_page.dart';

enum FlowNavTab {
  home('推荐', Icons.home_rounded),
  explore('探索', Icons.explore_rounded),
  library('音乐库', Icons.library_music_rounded),
  settings('设置', Icons.tune_rounded);

  const FlowNavTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Android Portrait floating Liquid Glass bottom tab bar with continuous
/// horizontal finger-drag pill tracking & spring settle (ported from Coda's `GlassTabBar`).
class GlassBottomTabBar extends StatefulWidget {
  const GlassBottomTabBar({
    super.key,
    required this.selectedTab,
    required this.onSelect,
  });

  final FlowNavTab selectedTab;
  final ValueChanged<FlowNavTab> onSelect;

  @override
  State<GlassBottomTabBar> createState() => _GlassBottomTabBarState();
}

class _GlassBottomTabBarState extends State<GlassBottomTabBar> {
  double? _dragX;
  bool _isDragging = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const tabs = FlowNavTab.values;
    final selectedIdx = tabs.indexOf(widget.selectedTab);

    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      interactive: true,
      padding: const EdgeInsets.all(4),
      child: SizedBox(
        height: FlowTheme.mobileTabBarHeight - 8,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalW = constraints.maxWidth;
            final cellW = totalW / tabs.length;
            final restCenter = cellW * (selectedIdx + 0.5);
            final pillCenter = _isDragging && _dragX != null
                ? _dragX!.clamp(cellW * 0.5, totalW - cellW * 0.5)
                : restCenter;

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (details) {
                setState(() {
                  _isDragging = true;
                  _dragX = details.localPosition.dx;
                });
              },
              onHorizontalDragUpdate: (details) {
                final x = details.localPosition.dx;
                final idx = (x / cellW).floor().clamp(0, tabs.length - 1);
                final hoveredTab = tabs[idx];
                setState(() {
                  _dragX = x;
                });
                if (hoveredTab != widget.selectedTab) {
                  HapticFeedback.selectionClick();
                  widget.onSelect(hoveredTab);
                }
              },
              onHorizontalDragEnd: (_) {
                setState(() {
                  _isDragging = false;
                  _dragX = null;
                });
              },
              onHorizontalDragCancel: () {
                setState(() {
                  _isDragging = false;
                  _dragX = null;
                });
              },
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: _isDragging
                        ? const Duration(milliseconds: 30)
                        : const Duration(milliseconds: 340),
                    curve: FlowTheme.snappySpringCurve,
                    left: pillCenter - (cellW - 8) / 2,
                    top: 0,
                    bottom: 0,
                    width: cellW - 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.black.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final tab in tabs)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (tab != widget.selectedTab) {
                                HapticFeedback.selectionClick();
                                widget.onSelect(tab);
                              }
                            },
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  tab.icon,
                                  size: 22,
                                  color: tab == widget.selectedTab
                                      ? FlowTheme.accent
                                      : Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.75),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tab.label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: tab == widget.selectedTab
                                        ? FlowTheme.accent
                                        : Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Floating Liquid Glass Mini-Player capsule for Android Portrait & Landscape.
/// Tap or swipe upward to open the full-screen Fluid Now Playing page.
class FloatingMiniPlayerCapsule extends ConsumerWidget {
  const FloatingMiniPlayerCapsule({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final coverUrl = track.resizedCover(128);

    return GestureDetector(
      onTap: () => NowPlayingPage.present(context),
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -320) {
          NowPlayingPage.present(context);
        }
      },
      child: GlassSurface(
        borderRadius: BorderRadius.circular(999),
        interactive: true,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 5 : 7,
        ),
        child: SizedBox(
          height: (compact ? 42 : FlowTheme.mobileMiniPlayerHeight) -
              (compact ? 10 : 14),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: (coverUrl != null && coverUrl.isNotEmpty)
                    ? Image.network(
                        coverUrl,
                        width: compact ? 34 : 40,
                        height: compact ? 34 : 40,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _miniFallback(compact),
                      )
                    : _miniFallback(compact),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 13 : 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!compact)
                      Text(
                        track.artistNames,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (!compact)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '上一首',
                  onPressed: controller.previous,
                  icon: const Icon(Icons.skip_previous_rounded, size: 22),
                ),
              GestureDetector(
                onTap: controller.togglePlayPause,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: playback.isLoading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: FlowTheme.accent,
                            ),
                          )
                        : Icon(
                            playback.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 25,
                          ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '下一首',
                onPressed: controller.next,
                icon: const Icon(Icons.skip_next_rounded, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniFallback(bool compact) {
    final s = compact ? 34.0 : 40.0;
    return Container(
      width: s,
      height: s,
      color: FlowTheme.accent.withValues(alpha: 0.25),
      child: const Icon(Icons.music_note_rounded, size: 18),
    );
  }
}

/// Android Landscape 3-capsule chrome bar modeled on Coda's `LandscapeChromeBar`:
/// Left navigation shortcuts + Center Mini-Player + Right Cover Flow toggle!
class LandscapeThreeCapsuleBar extends ConsumerWidget {
  const LandscapeThreeCapsuleBar({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
    required this.coverFlowActive,
    required this.onToggleCoverFlow,
  });

  final FlowNavTab selectedTab;
  final ValueChanged<FlowNavTab> onSelectTab;
  final bool coverFlowActive;
  final VoidCallback onToggleCoverFlow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(playerControllerProvider).hasTrack;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SizedBox(
      height: FlowTheme.landscapeBarHeight,
      child: Row(
        children: [
          // Left navigation capsule
          GlassSurface(
            borderRadius: BorderRadius.circular(999),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final tab in FlowNavTab.values)
                  GestureDetector(
                    onTap: () => onSelectTab(tab),
                    child: AnimatedContainer(
                      duration: FlowTheme.quickDuration,
                      width: 44,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tab == selectedTab
                            ? (isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.08))
                            : Colors.transparent,
                      ),
                      child: Icon(
                        tab.icon,
                        size: 20,
                        color: tab == selectedTab
                            ? FlowTheme.accent
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          // Center mini player
          Expanded(
            child: hasTrack
                ? const FloatingMiniPlayerCapsule(compact: true)
                : const SizedBox.shrink(),
          ),
          const SizedBox(width: 10),
          // Right Cover Flow quick toggle capsule
          FloatingGlassCircleButton(
            icon: coverFlowActive
                ? Icons.grid_view_rounded
                : Icons.view_carousel_rounded,
            diameter: 48,
            iconSize: 21,
            iconColor: coverFlowActive ? FlowTheme.accent : null,
            tooltip: coverFlowActive ? '退出封面流' : '3D 封面流',
            onTap: onToggleCoverFlow,
          ),
        ],
      ),
    );
  }
}

/// Windows / macOS Wide Desktop Left Translucent Sidebar.
class DesktopGlassSidebar extends ConsumerWidget {
  const DesktopGlassSidebar({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
  });

  final FlowNavTab selectedTab;
  final ValueChanged<FlowNavTab> onSelectTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final playback = ref.watch(playerControllerProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 0, 14),
      child: GlassSurface(
        borderRadius: BorderRadius.circular(24),
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
        child: SizedBox(
          width: FlowTheme.desktopSidebarWidth - 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Brand header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: FlowTheme.accentGradient,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: FlowTheme.accent.withValues(alpha: 0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.graphic_eq_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '流光音乐',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          'FlowMusic',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              for (final tab in FlowNavTab.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _SidebarTile(
                    icon: tab.icon,
                    label: tab.label,
                    selected: selectedTab == tab,
                    isDark: isDark,
                    onTap: () => onSelectTab(tab),
                  ),
                ),

              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                child: Divider(height: 1),
              ),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  '我的资料',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
              const SizedBox(height: 8),
              _SidebarStatChip(
                icon: Icons.favorite_rounded,
                iconColor: FlowTheme.accent,
                label: '我喜欢的音乐',
                count: playback.likedTracks.length,
                onTap: () => onSelectTab(FlowNavTab.library),
              ),
              const SizedBox(height: 4),
              _SidebarStatChip(
                icon: Icons.history_rounded,
                iconColor: Colors.amber,
                label: '最近播放',
                count: playback.recentTracks.length,
                onTap: () => onSelectTab(FlowNavTab.library),
              ),

              const Spacer(),

              // Account footer badge
              GestureDetector(
                onTap: () => onSelectTab(FlowNavTab.library),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: FlowTheme.accent.withValues(
                          alpha: 0.2,
                        ),
                        backgroundImage:
                            settings.accountProfile?.avatarUrl != null
                            ? NetworkImage(settings.accountProfile!.avatarUrl!)
                            : null,
                        child: settings.accountProfile?.avatarUrl == null
                            ? const Icon(
                                Icons.person_rounded,
                                size: 17,
                                color: FlowTheme.accent,
                              )
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              settings.accountProfile?.nickname ?? '网易云音乐 · 访客',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              settings.isLoggedIn ? '已连接网易云账号' : '点击前往音乐库登录',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ],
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

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: FlowTheme.quickDuration,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? FlowTheme.accent.withValues(alpha: isDark ? 0.20 : 0.12)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: selected
                  ? FlowTheme.accent
                  : Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.78),
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? FlowTheme.accent
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarStatChip extends StatelessWidget {
  const _SidebarStatChip({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.count,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 17, color: iconColor),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              '$count',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Windows / macOS Wide Desktop Floating Bottom Capsule Player Bar.
class DesktopFloatingPlayerBar extends ConsumerWidget {
  const DesktopFloatingPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack;
    if (track == null) return const SizedBox.shrink();

    final coverUrl = track.resizedCover(128);
    final liked = playback.isLiked(track);

    return GlassSurface(
      borderRadius: BorderRadius.circular(22),
      interactive: true,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SizedBox(
        height: FlowTheme.desktopPlayerBarHeight - 16,
        child: Row(
          children: [
            // Left: Cover + Title + Like (click opens full-screen Fluid NowPlaying)
            Expanded(
              flex: 3,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => NowPlayingPage.present(context),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: (coverUrl != null && coverUrl.isNotEmpty)
                          ? Image.network(
                              coverUrl,
                              width: 46,
                              height: 46,
                              fit: BoxFit.cover,
                            )
                          : Container(
                              width: 46,
                              height: 46,
                              color: FlowTheme.accent.withValues(alpha: 0.2),
                              child: const Icon(Icons.music_note_rounded),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artistNames,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: liked ? '取消喜欢' : '喜欢',
                      onPressed: () => controller.toggleLike(track),
                      icon: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 19,
                        color: liked ? FlowTheme.accent : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Center: Transport + Progress bar
            Expanded(
              flex: 5,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 28,
                        ),
                        onPressed: controller.previous,
                        icon: const Icon(Icons.skip_previous_rounded, size: 23),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: controller.togglePlayPause,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: FlowTheme.accentGradient,
                          ),
                          child: Center(
                            child: playback.isLoading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    playback.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.white,
                                    size: 21,
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 28,
                        ),
                        onPressed: controller.next,
                        icon: const Icon(Icons.skip_next_rounded, size: 23),
                      ),
                    ],
                  ),
                  SizedBox(
                    height: 14,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: FlowTheme.accent,
                        inactiveTrackColor: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.16),
                        thumbColor: FlowTheme.accent,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 4.5,
                        ),
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(
                        value: playback.progressRatio,
                        onChanged: (ratio) {
                          final ms =
                              (ratio * playback.duration.inMilliseconds)
                                  .round();
                          controller.seek(Duration(milliseconds: ms));
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Right: Quality label + Volume + Open Full-Screen Lyrics button
            Expanded(
              flex: 3,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (playback.streamInfo != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: FlowTheme.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        playback.streamInfo!.badgeText,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: FlowTheme.accent,
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 88,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        activeTrackColor: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.65),
                        inactiveTrackColor: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.16),
                        thumbColor: Theme.of(context).colorScheme.onSurface,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 4,
                        ),
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(
                        value: playback.volume,
                        onChanged: controller.setVolume,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: '展开流光歌词页',
                    onPressed: () => NowPlayingPage.present(context),
                    icon: const Icon(Icons.lyrics_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
