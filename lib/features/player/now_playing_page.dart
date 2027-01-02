import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/sliver_list/super_sliver_list.dart';

import '../../app/theme.dart';
import '../../core/models/lyric_models.dart';
import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/fluid_artwork_background.dart';
import '../../ui/ui.dart';
import '../../widgets/plate.dart';
import '../../widgets/track_menu.dart';
import '../detail/anchor_detail_page.dart';
import '../detail/collection_detail_page.dart';
import '../explore/explore_page.dart';
import '../library/login_sheet.dart';
import '../../core/player/playback_timeline.dart';
import 'karaoke_lyrics_view.dart';
import 'player_layout.dart';

import 'playback_progress.dart';

part 'player_controls.dart';
part 'player_glass.dart';
part 'player_panels.dart';

/// Artwork, title, three transport buttons and the rail are permanent
/// siblings. Opening no longer swaps out the dock, reparents a GlobalKey,
/// drops a progress listener, or creates a second playhead.
class PlaybackSurface extends ConsumerStatefulWidget {
  const PlaybackSurface({
    super.key,
    required this.dock,
    required this.expansion,
    required this.onToggle,
  });
  final Rect dock;
  final ValueListenable<double> expansion;
  final VoidCallback onToggle;

  @override
  ConsumerState<PlaybackSurface> createState() => _PlaybackSurfaceState();
}

class _PlaybackSurfaceState extends ConsumerState<PlaybackSurface>
    with TickerProviderStateMixin {
  late final _swipe = _RecordSwipe(
    ref.read(playerControllerProvider.notifier),
    this,
  );
  late final _panelShare = SpringValue(
    vsync: this,
    value: 0,
    spring: Springs.page,
  );
  SpringValue? _orientation;
  int _panel = 0;
  bool _showPanel = false;
  bool _visited = false;
  bool _opened = false;
  String _lastError = '';
  late final _light = _DockLight(this);

  @override
  void initState() {
    super.initState();
    FluidArtworkBackground.prewarm();
    final savedMode =
        ref
            .read(sharedPreferencesProvider)
            .getInt('flow_preferred_player_mode') ??
        0;
    if (savedMode == 1) {
      _showPanel = true;
      _visited = true;
      _panel = 0;
      _panelShare.jumpTo(1.0);
    }
  }

  void _select(int mode) {
    setState(() {
      _showPanel = mode != 0;
      if (_showPanel) {
        _visited = true;
        _panel = mode - 1;
      }
    });
    if (mode == 0 || mode == 1) {
      unawaited(
        ref
            .read(sharedPreferencesProvider)
            .setInt('flow_preferred_player_mode', mode),
      );
    }
    final next = _showPanel ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _panelShare.jumpTo(next);
    } else {
      _panelShare.target = next;
    }
  }

  @override
  void dispose() {
    _light.dispose();
    _swipe.dispose();
    _panelShare.dispose();
    _orientation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(playerPresentationProvider);
    final controller = ref.read(playerControllerProvider.notifier);
    final track = playback.currentTrack;
    final theme = watchFlowTheme(ref, Brightness.dark);
    final dockTheme = Theme.of(context);
    final scheme = dockTheme.colorScheme;
    final safe = MediaQuery.paddingOf(context);
    final scrollStyle = ScrollConfiguration.of(context);
    // The portal fills the window even when only the dock is visible.
    // A desktop scrollbar around its positioning viewport can otherwise
    // catch taps above the dock. Lists inside still use the ambient style.
    final overlayScroll = scrollStyle.copyWith(scrollbars: false);
    final scaler = MediaQuery.textScalerOf(context).scale(16) / 16;
    if (track == null) return const SizedBox.shrink();
    if (playback.errorMessage case final message?) _lastError = message;

    return LayoutBuilder(
      builder: (context, box) {
        final area = safe.deflateSize(box.biggest);
        final wide = PlayerLayout.isWide(area);
        final dock = widget.dock.translate(-safe.left, -safe.top);
        final height = math.max(
          PlayerLayout.minimumHeight(wide, scaler),
          area.height,
        );
        final size = Size(area.width, height);
        // Expensive children are constructed outside the frame builder.
        final page = _PanelContent(
          panel: _panel,
          wide: wide,
          height: height,
          playback: playback,
          controller: controller,
        );
        final backdrop = FluidArtworkBackground(
          artworkUrl: track.resizedCover(512),
          playing: playback.isPlaying,
          forceDark: true,
        );
        final dockInk = scheme.onSurface;
        final stacked = PlayerLayout.isPortraitTablet(area) ? 1.0 : 0.0;
        final orientation = _orientation ??= SpringValue(
          vsync: this,
          value: stacked,
          spring: const SpringSpec(65, .94),
        );
        if (MediaQuery.disableAnimationsOf(context) ||
            widget.expansion.value == 0) {
          orientation.jumpTo(stacked);
        } else {
          orientation.target = stacked;
        }
        final pulse = Listenable.merge([
          widget.expansion,
          _panelShare,
          orientation,
        ]);
        final close = _GlassCircleButton(
          glyph: AppGlyphs.chevronDown,
          tooltip: '收起播放页',
          onPressed: widget.onToggle,
        );
        final quality = _OpticalQualityMenuButton(
          compact: PlayerLayout.compactQuality(area, scaler),
          playback: playback,
          controller: controller,
        );
        final modeItems = playback.isSpokenTrack ? _spokenModes : _modes;
        final modeBar = _PlaybackNavigation(
          selectedIndex: _showPanel ? _panel + 1 : 0,
          items: modeItems,
          onSelect: _select,
        );
        final wideModes = _PlaybackNavigation(
          compact: true,
          selectedIndex: _panel,
          items: modeItems.sublist(1),
          onSelect: (v) => _select(v + 1),
        );
        final controls = _transport(playback, controller);
        final lightDock = scheme.brightness == Brightness.light;
        final dockLike = _like(track, playback, controller, ink: dockInk);
        final like = _like(track, playback, controller);
        return SpringBuilder(
          value: wide ? 1 : 0,
          spring: Springs.size,
          builder: (context, wideShare, _) => SpringBuilder(
            value: playback.errorMessage == null ? 0 : 1,
            spring: Springs.size,
            builder: (context, errorShare, _) {
              final split = wideShare.clamp(0.0, 1.0);
              // Resizing, orientation and panel changes invalidate the target
              // layout. A drag alone only interpolates from the dock to it.
              (double, double)? prior;
              late PlayerLayout layout;
              return AnimatedBuilder(
                animation: pulse,
                builder: (context, _) {
                  final raw = widget.expansion.value;
                  final amount = SurfaceMotion.progress(raw);
                  // The mask stops at the screen. The sleeve and the resting
                  // glass finish the last few pixels of the spring together.
                  final settle = SurfaceMotion.rebound(raw);
                  final drift = -math.min(0.0, settle) * 106;
                  final resting = drift == 0 ? dock : dock.translate(0, drift);
                  _opened |= amount > 0;
                  final panel = _panelShare.value.clamp(0.0, 1.0);
                  final target = (panel, orientation.value);
                  if (prior != target) {
                    layout = PlayerLayout.resolve(
                      size: size,
                      textScale: scaler,
                      split: split,
                      tabletProgress: orientation.value,
                      panel: panel,
                      errorShare: errorShare.clamp(0, 1),
                    );
                    prior = target;
                  }
                  final flight = PlayerFlight(layout, resting, amount);
                  final main = flight.during(.62, .96);
                  final tools = flight.during(.80, 1);
                  final toDark = flight.during(.12, .41);
                  final foreground = Color.lerp(
                    dockInk,
                    const Color(0xffffffff),
                    toDark,
                  )!;
                  final visibleControls = lightDock && toDark < 1
                      ? _transport(
                          playback,
                          controller,
                          ink: foreground,
                          primary: Color.lerp(
                            scheme.primary,
                            const Color(0xffe1e7ee),
                            toDark,
                          )!,
                          onPrimary: Color.lerp(
                            scheme.onPrimary,
                            const Color(0xff22252b),
                            toDark,
                          )!,
                        )
                      : controls;
                  final accent = Color.lerp(dockInk, scheme.primary, .42)!;
                  final mini = flight.mini;
                  final compact = flight.captionCompact;
                  final dockExtras =
                      mini.wideShare * (1 - flight.during(.0, .17));
                  final isShort = height > area.height;
                  final slots = Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (_opened)
                        Positioned.fill(
                          key: const ValueKey('full-frame'),
                          // Keep the same queue position, lyric measurements
                          // and texture while the transport is minimized.
                          child: Offstage(
                            offstage: amount <= 0,
                            child: TickerMode(
                              enabled: amount > 0,
                              child: ExcludeFocus(
                                excluding: amount < .5,
                                child: NowPlayingPage(
                                  expansion: amount,
                                  underneath: scheme.brightness,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      if (_visited || wide || split > .001)
                                        _place(
                                          flight.pane,
                                          TickerMode(
                                            enabled: layout.paneOpacity > .001,
                                            child: Roomy(
                                              least: 220,
                                              child: page,
                                            ),
                                          ),
                                          key: const ValueKey('player-pane'),
                                          opacity:
                                              layout.paneOpacity *
                                              flight.during(.62, 1),
                                        ),
                                      if (layout.error.height > 0)
                                        _place(
                                          layout.error,
                                          GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap:
                                                playback.requiresXimalayaLogin
                                                ? () => XimalayaLoginSheet.show(
                                                    context,
                                                  )
                                                : null,
                                            child: SingleChildScrollView(
                                              child: Text(
                                                playback.requiresXimalayaLogin
                                                    ? '$_lastError · 点此登录'
                                                    : _lastError,
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                  color: Color(0xffffb4ab),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                          key: const ValueKey('player-error'),
                                          content: true,
                                          opacity:
                                              (layout.error.height / 24).clamp(
                                                0.0,
                                                1.0,
                                              ) *
                                              main,
                                        ),
                                      if (layout.volumeOpacity > 0)
                                        _place(
                                          flight.volume,
                                          Row(
                                            children: [
                                              const GlyphIcon(
                                                MusicGlyphs.volume,
                                                size: 18,
                                                color: Color(0xa8ffffff),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Consumer(
                                                  builder: (context, ref, _) =>
                                                      _GlowingInlineBar(
                                                        value: ref.watch(
                                                          playerControllerProvider
                                                              .select(
                                                                (s) => s.volume,
                                                              ),
                                                        ),
                                                        onChanged: controller
                                                            .setVolume,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          key: const ValueKey('player-volume'),
                                          content: true,
                                          opacity: layout.volumeOpacity * tools,
                                        ),
                                      _place(
                                        const Rect.fromLTWH(16, 10, 40, 40),
                                        close,
                                        key: const ValueKey('player-close'),
                                        opacity: tools,
                                      ),
                                      _place(
                                        Rect.fromLTWH(
                                          size.width - 104,
                                          8,
                                          88,
                                          44,
                                        ),
                                        _PlayerTools(controller: controller),
                                        key: const ValueKey('player-tools'),
                                        opacity: tools,
                                      ),
                                      _place(
                                        flight.quality,
                                        Align(
                                          alignment: Alignment.center,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: quality,
                                          ),
                                        ),
                                        key: const ValueKey('player-quality'),
                                        opacity: tools,
                                      ),
                                      if (split < 1)
                                        _place(
                                          layout.bottomTabs,
                                          modeBar,
                                          key: const ValueKey('player-modes'),
                                          opacity: (1 - split) * main,
                                        ),
                                      if (split > 0)
                                        _place(
                                          flight.topTabs,
                                          wideModes,
                                          key: const ValueKey(
                                            'player-wide-modes',
                                          ),
                                          opacity: split * tools,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                      _place(
                        flight.cover,
                        Transform.scale(
                          scale: 1 + math.max(0.0, settle) * .92,
                          child: _RecordHandle(
                            motion: _swipe,
                            sleeve: true,
                            travel: ui.lerpDouble(
                              10,
                              math.min(
                                flight.cover.width * .26,
                                math
                                    .min(
                                      flight.cover.left,
                                      area.width - flight.cover.right,
                                    )
                                    .clamp(0.0, 76.0),
                              ),
                              1 - compact,
                            )!,
                            child: _BreathingArtwork(
                              track: track,
                              side: flight.cover.width,
                              radius: flight.coverRadius,
                              compact: compact,
                              isPlaying: playback.isPlaying,
                              onTap: () => amount < .9
                                  ? widget.onToggle()
                                  : _select(split > .5 || !_showPanel ? 1 : 0),
                            ),
                          ),
                        ),
                        key: const ValueKey('player-sleeve'),
                      ),
                      if (!playback.isSpokenTrack &&
                          !playback.lyrics.isEmpty &&
                          !playback.lyrics.isPlainIntro &&
                          flight.cover.height >= 180)
                        _place(
                          Rect.fromLTRB(
                            flight.cover.left + 10,
                            flight.cover.bottom - 64,
                            flight.cover.right - 10,
                            flight.cover.bottom - 8,
                          ),
                          _CoverInlineLyricsPreview(
                            timeline: controller.timeline,
                            lyrics: playback.lyrics,
                            onTap: () => _select(1),
                          ),
                          key: const ValueKey('player-inline-lyrics'),
                          content: true,
                          opacity:
                              (1 - split) *
                              (1 - ((panel / .34).clamp(0.0, 1.0))) *
                              main,
                        ),
                      _place(
                        flight.title,
                        _RecordHandle(
                          motion: _swipe,
                          child: _PlayerCaption(
                            track: track,
                            timeline: controller.timeline,
                            lyrics: playback.lyrics,
                            isPlaying: playback.isPlaying,
                            expansion: amount,
                            foreground: foreground,
                            compact: compact,
                            like: like,
                            onOpen: amount < .9 ? widget.onToggle : null,
                          ),
                        ),
                        key: const ValueKey('player-caption'),
                      ),
                      if (dockExtras > 0)
                        _place(
                          Rect.fromCenter(
                            center: Offset(
                              mini.button(1).left - 65,
                              mini.centerY,
                            ),
                            width: 124,
                            height: 40,
                          ),
                          _DockExtras(
                            ink: dockInk,
                            like: dockLike,
                            badge: playback.streamInfo?.badgeText,
                          ),
                          opacity: dockExtras,
                          key: const ValueKey('player-extras'),
                        ),
                      for (final (index, button) in visibleControls.indexed)
                        _place(
                          flight.button(index),
                          FittedBox(fit: BoxFit.contain, child: button),
                          opacity: index == 0 || index == 4 ? main : 1,
                          content: index != 2,
                          key: ValueKey('player-button-$index'),
                        ),
                      _place(
                        flight.seek,
                        PlaybackProgress(
                          timeline: controller.timeline,
                          expanded: flight.during(.39, 1),
                          onSeek: controller.seek,
                          foreground: foreground,
                          accent: accent,
                          trial: playback.streamInfo?.isTrial == true,
                        ),
                        key: const ValueKey('player-progress'),
                      ),
                    ],
                  );
                  final glassOrigin = drift == 0
                      ? widget.dock
                      : widget.dock.translate(0, drift);
                  return _DockContact(
                    rect: glassOrigin,
                    expansion: amount,
                    light: _light,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        _PlayerBackdrop(
                          viewport: box.biggest,
                          origin: glassOrigin,
                          flight: flight,
                          contact: _light,
                          onOpen: widget.onToggle,
                          backdrop: backdrop,
                        ),
                        Theme(
                          data: theme,
                          child: DefaultTextStyle(
                            style: theme.bodyTextStyle,
                            child: Padding(
                              padding: safe,
                              child: ScrollConfiguration(
                                behavior: overlayScroll,
                                child: SingleChildScrollView(
                                  hitTestBehavior: HitTestBehavior.deferToChild,
                                  physics: isShort && amount > .9
                                      ? const ClampingScrollPhysics()
                                      : const NeverScrollableScrollPhysics(),
                                  clipBehavior: Clip.none,
                                  // Only the expanded frame owns vertical overflow.
                                  // Returning from a scrolled short viewport must
                                  // bring the rail back to the physical dock anchor.
                                  child: SizedBox(
                                    width: size.width,
                                    height: isShort
                                        ? ui.lerpDouble(
                                            area.height,
                                            height,
                                            amount,
                                          )
                                        : height,
                                    // Inherit the dock's glass group through
                                    // the portal. The play lens and the rail
                                    // sample the same unrefracted scene.
                                    child: ScrollConfiguration(
                                      behavior: scrollStyle,
                                      child: slots,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  static const _modes = [
    (MusicGlyphs.album, '封面'),
    (MusicGlyphs.lyrics, '歌词'),
    (MusicGlyphs.comments, '热评'),
    (MusicGlyphs.queue, '队列'),
  ];

  static const _spokenModes = [
    (MusicGlyphs.album, '封面'),
    (MusicGlyphs.lyrics, '简介'),
    (MusicGlyphs.comments, '热评'),
    (MusicGlyphs.queue, '队列'),
  ];

  Widget _place(
    Rect bounds,
    Widget child, {
    double opacity = 1,
    bool content = false,
    Key? key,
  }) => Positioned.fromRect(
    key: key,
    rect: bounds,
    child: Offstage(
      offstage: opacity <= .0001,
      child: IgnorePointer(
        ignoring: opacity < .55,
        child: content
            ? Fade.content(opacity: opacity.clamp(0, 1), child: child)
            : Fade(opacity: opacity.clamp(0, 1), child: child),
      ),
    ),
  );

  Widget _like(
    Track track,
    PlaybackState playback,
    PlayerController controller, {
    Color ink = const Color(0xffffffff),
  }) {
    final liked = playback.isLiked(track);
    return _GlassCircleButton(
      glyph: liked ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
      color: liked ? const Color(0xFFFF7179) : ink,
      tooltip: liked ? '取消喜欢' : '喜欢',
      onPressed: () {
        HapticFeedback.lightImpact();
        controller.toggleLike(track);
      },
    );
  }

  List<Widget> _transport(
    PlaybackState playback,
    PlayerController controller, {
    Color ink = const Color(0xffffffff),
    Color primary = const Color(0xffe1e7ee),
    Color onPrimary = const Color(0xff22252b),
  }) {
    final spoken = playback.isSpokenTrack;
    final single = playback.repeatMode == PlaybackRepeatMode.repeatOne;
    final sequential = playback.repeatMode == PlaybackRepeatMode.sequential;
    final shuffled = playback.repeatMode == PlaybackRepeatMode.shuffle;
    final dock = DockLayout(widget.dock);
    return [
      spoken
          ? _SpokenSeekButton(
              key: const ValueKey('spoken-minus15'),
              label: '−15',
              tooltip: '快退 15 秒',
              forward: false,
              ink: ink,
              onPressed: () =>
                  controller.seekRelative(const Duration(seconds: -15)),
            )
          : _TransportGlowIcon(
              glyph: MusicGlyphs.shuffle,
              size: 23,
              boxSize: 42,
              alpha: .85,
              active: shuffled,
              tooltip: shuffled ? '关闭随机播放' : '随机播放',
              onPressed: controller.toggleShuffle,
            ),
      _TransportGlowIcon(
        glyph: MusicGlyphs.skipPrevious,
        size: 28,
        boxSize: 48,
        ink: ink,
        tooltip: spoken ? '上一集' : '上一首',
        onPressed: controller.previous,
      ),
      ValueListenableBuilder<double>(
        valueListenable: widget.expansion,
        builder: (context, raw, _) => _PrimaryOpticalPlayButton(
          isPlaying: playback.isPlaying,
          isLoading: playback.isLoading,
          diameter: 66,
          // The FittedBox scales the 66 dp control to the actual slot. Use
          // the cover's corner proportion before the transport spreads out.
          activeRadius: ui.lerpDouble(
            66 * dock.coverRadius / math.max(1, dock.side),
            FlowRadius.album,
            SurfaceMotion.progress(raw),
          )!,
          fill: primary,
          foreground: onPrimary,
          onPressed: controller.togglePlayPause,
        ),
      ),
      _TransportGlowIcon(
        glyph: MusicGlyphs.skipNext,
        size: 28,
        boxSize: 48,
        ink: ink,
        tooltip: spoken ? '下一集' : '下一首',
        onPressed: controller.next,
      ),
      spoken
          ? _SpokenSeekButton(
              key: const ValueKey('spoken-plus15'),
              label: '+15',
              tooltip: '快进 15 秒',
              forward: true,
              ink: ink,
              onPressed: () =>
                  controller.seekRelative(const Duration(seconds: 15)),
            )
          : _TransportGlowIcon(
              glyph: single
                  ? MusicGlyphs.repeatOne
                  : (sequential ? MusicGlyphs.sequential : MusicGlyphs.repeat),
              size: 23,
              boxSize: 42,
              alpha: .85,
              active: single || sequential,
              tooltip: single ? '恢复列表循环' : '单曲循环',
              onPressed: controller.toggleRepeatOne,
            ),
    ];
  }
}

/// The expanded layer owns the secondary controls and panel state.
/// It stays offstage when closed so the panel scroll positions survive.
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({
    super.key,
    required this.expansion,
    required this.underneath,
    required this.child,
  });
  final double expansion;
  final Brightness underneath;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The bounds of this widget start *below* the cutout, while its
    // backdrop paints past both insets. Match the system annotations to
    // that actual coverage as each edge of the sheet passes underneath.
    final dark = underneath == Brightness.dark;
    final top = dark || expansion > .90;
    final bottom = dark || expansion > .75;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      sized: false,
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: top ? Brightness.light : Brightness.dark,
        statusBarBrightness: top ? Brightness.dark : Brightness.light,
        systemNavigationBarIconBrightness: bottom
            ? Brightness.light
            : Brightness.dark,
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
      child: child,
    );
  }
}

class _PanelContent extends StatelessWidget {
  const _PanelContent({
    required this.panel,
    required this.wide,
    required this.height,
    required this.playback,
    required this.controller,
  });
  final int panel;
  final bool wide;
  final double height;
  final PlaybackState playback;
  final PlayerController controller;
  @override
  Widget build(BuildContext context) => PageStage(
    index: panel,
    itemCount: 3,
    axis: wide ? Axis.vertical : Axis.horizontal,
    distance: 26,
    retainDuringTransition: (_, entering) => !entering,
    pageBuilder: (context, index, active) => TickerMode(
      enabled: active,
      child: switch (index) {
        0 =>
          playback.isSpokenTrack
              ? _PlainIntroPane(playback: playback)
              : KaraokeLyricsView(compactAlignment: !wide || height < 480),
        1 => _CommentsPane(playback: playback),
        _ => _QueuePane(playback: playback, controller: controller),
      },
    ),
  );
}
