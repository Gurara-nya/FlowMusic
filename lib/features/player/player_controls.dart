part of 'now_playing_page.dart';

class _PlayerCaption extends StatelessWidget {
  const _PlayerCaption({
    required this.track,
    required this.timeline,
    required this.lyrics,
    required this.isPlaying,
    required this.expansion,
    required this.foreground,
    required this.compact,
    required this.like,
    required this.onOpen,
  });
  final Track track;
  final PlaybackTimeline timeline;
  final ParsedLyrics lyrics;
  final bool isPlaying;
  final double expansion;
  final Color foreground;
  final double compact;
  final Widget like;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final subtitle = foreground.withValues(alpha: .72);
    final show = 1 - compact;
    final byline = TextStyle(
      color: subtitle,
      height: 1.2,
      fontSize: ui.lerpDouble(15, 12.5, compact),
      fontWeight: FontWeight.w500,
    );
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            onTap: onOpen,
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChangingText(
                  track.name,
                  style: TextStyle(
                    color: foreground,
                    fontSize: ui.lerpDouble(23, 15.5, compact),
                    height: 1.20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.2,
                  ),
                ),
                const SizedBox(height: 2),
                _LiveCaptionByline(
                  track: track,
                  timeline: timeline,
                  lyrics: lyrics,
                  isPlaying: isPlaying,
                  expansion: expansion,
                  showAlbumShare: show,
                  bylineStyle: byline,
                  subtitleColor: subtitle,
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: show * 52,
          child: Align(
            alignment: Alignment.centerRight,
            child: IgnorePointer(
              ignoring: show < .65,
              child: Fade(
                opacity: show,
                child: FittedBox(fit: BoxFit.scaleDown, child: like),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Efficiently tracks active lyric line changes on [timeline] without
/// invalidating parent layouts on intra-line ticks. Shows the active lyric
/// line in the minimized bottom dock and smooth-fades back to artist/album
/// when expanded or when no lyric line is active.
class _LiveCaptionByline extends StatefulWidget {
  const _LiveCaptionByline({
    required this.track,
    required this.timeline,
    required this.lyrics,
    required this.isPlaying,
    required this.expansion,
    required this.showAlbumShare,
    required this.bylineStyle,
    required this.subtitleColor,
  });

  final Track track;
  final PlaybackTimeline timeline;
  final ParsedLyrics lyrics;
  final bool isPlaying;
  final double expansion;
  final double showAlbumShare;
  final TextStyle bylineStyle;
  final Color subtitleColor;

  @override
  State<_LiveCaptionByline> createState() => _LiveCaptionBylineState();
}

class _LiveCaptionBylineState extends State<_LiveCaptionByline> {
  int _activeIndex = -1;

  bool get _canRollLyrics =>
      widget.track.platform != MusicPlatformId.ximalaya &&
      !widget.lyrics.isEmpty &&
      !widget.lyrics.isPlainIntro;

  @override
  void initState() {
    super.initState();
    widget.timeline.addListener(_onTick);
    _syncLine(notify: false);
  }

  @override
  void didUpdateWidget(covariant _LiveCaptionByline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timeline != widget.timeline) {
      oldWidget.timeline.removeListener(_onTick);
      widget.timeline.addListener(_onTick);
    }
    if (oldWidget.lyrics != widget.lyrics || oldWidget.track != widget.track) {
      _syncLine(notify: false);
    }
  }

  @override
  void dispose() {
    widget.timeline.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() => _syncLine(notify: true);

  void _syncLine({required bool notify}) {
    final next = _canRollLyrics
        ? widget.lyrics.activeLineIndex(widget.timeline.value)
        : -1;
    if (next == _activeIndex) return;
    if (notify && mounted) {
      setState(() => _activeIndex = next);
    } else {
      _activeIndex = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final showLiveLyric =
        widget.expansion < 0.08 &&
        _canRollLyrics &&
        widget.isPlaying &&
        _activeIndex >= 0 &&
        _activeIndex < widget.lyrics.lines.length;

    final lyricLine = showLiveLyric
        ? widget.lyrics.lines[_activeIndex].text.trim()
        : '';

    return SpringSwap(
      resizes: false,
      child: lyricLine.isNotEmpty
          ? Align(
              key: ValueKey(('dock-lyric', track.id, _activeIndex)),
              alignment: Alignment.centerLeft,
              child: Text(
                lyricLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: widget.bylineStyle.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          : LayoutBuilder(
              key: ValueKey((track.artistNames, track.album.name)),
              builder: (context, box) => Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth),
                    child: Text(
                      track.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: widget.bylineStyle,
                    ),
                  ),
                  if (track.album.name.isNotEmpty)
                    Expanded(
                      child: Text(
                        ' · ${track.album.name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: widget.bylineStyle.copyWith(
                          color: widget.subtitleColor.withValues(
                            alpha: widget.subtitleColor.a * widget.showAlbumShare,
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

/// Two-line synced lyric preview pill displayed directly on the phone portrait
/// cover view (`封面` mode). Tapping opens the full-screen karaoke lyrics pane.
class _CoverInlineLyricsPreview extends ConsumerStatefulWidget {
  const _CoverInlineLyricsPreview({
    required this.timeline,
    required this.lyrics,
    required this.onTap,
  });

  final PlaybackTimeline timeline;
  final ParsedLyrics lyrics;
  final VoidCallback onTap;

  @override
  ConsumerState<_CoverInlineLyricsPreview> createState() =>
      _CoverInlineLyricsPreviewState();
}

class _CoverInlineLyricsPreviewState
    extends ConsumerState<_CoverInlineLyricsPreview> {
  int _activeIndex = -1;

  @override
  void initState() {
    super.initState();
    widget.timeline.addListener(_onTick);
    _activeIndex = widget.lyrics.activeLineIndex(widget.timeline.value);
  }

  @override
  void didUpdateWidget(covariant _CoverInlineLyricsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.timeline != widget.timeline) {
      oldWidget.timeline.removeListener(_onTick);
      widget.timeline.addListener(_onTick);
    }
    if (oldWidget.lyrics != widget.lyrics) {
      _activeIndex = widget.lyrics.activeLineIndex(widget.timeline.value);
    }
  }

  @override
  void dispose() {
    widget.timeline.removeListener(_onTick);
    super.dispose();
  }

  void _onTick() {
    final next = widget.lyrics.activeLineIndex(widget.timeline.value);
    if (next != _activeIndex && mounted) {
      setState(() => _activeIndex = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showTrans = ref.watch(
      appSettingsProvider.select((s) => s.showTranslation),
    );
    final lines = widget.lyrics.lines;
    if (lines.isEmpty) return const SizedBox.shrink();

    final idx = _activeIndex >= 0 ? _activeIndex : 0;
    final current = lines[idx.clamp(0, lines.length - 1)];
    final secondary =
        (showTrans &&
            current.translation != null &&
            current.translation!.trim().isNotEmpty)
        ? current.translation!.trim()
        : (idx + 1 < lines.length ? lines[idx + 1].text.trim() : '');

    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: DecoratedBox(
        decoration: const ShapeDecoration(
          color: Color(0x9A14161B),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.all(Radius.circular(14)),
            side: BorderSide(color: Color(0x28FFFFFF), width: 0.8),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ChangingText(
                current.text,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
              if (secondary.isNotEmpty) ...[
                const SizedBox(height: 2),
                ChangingText(
                  secondary,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xBDFFFFFF),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DockExtras extends StatelessWidget {
  const _DockExtras({
    required this.ink,
    required this.like,
    required this.badge,
  });
  final Color ink;
  final Widget like;
  final String? badge;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.only(right: 7),
          child: ChangingText(
            badge ?? '',
            textAlign: TextAlign.right,
            style: AppTextStyle.caption2
                .of(context, emphasized: true)
                .copyWith(color: ink.withValues(alpha: .75)),
          ),
        ),
      ),
      like,
    ],
  );
}

class _PlayerTools extends ConsumerStatefulWidget {
  const _PlayerTools({required this.controller});
  final PlayerController controller;
  @override
  ConsumerState<_PlayerTools> createState() => _PlayerToolsState();
}

class _PlayerToolsState extends ConsumerState<_PlayerTools> {
  bool _busy = false;
  Future<void> _reload() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final spoken = ref.read(playerControllerProvider).isSpokenTrack;
      final updated = await widget.controller.refreshMetadata();
      if (mounted) {
        BannerHost.maybeOf(context)?.show(
          updated
              ? (spoken ? '已刷新简介和热评' : '已刷新歌词和热评')
              : '部分内容未能更新，已保留可用内容',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: TonalButtonTheme(
        glass: LiquidGlassScope.of(context),
        child: TonalButtonGroup(
          children: [
            AppBarActionButton(
              data: IconButtonData(
                glyph: Glyphs.search,
                tooltip: '搜索',
                onPressed: () {
                  final activePlatform =
                      ref.read(playerControllerProvider).currentTrack?.platform ??
                      MusicPlatformId.netease;
                  showSheet<void>(
                    context: context,
                    builder: (_) => ProviderScope(
                      overrides: [
                        browsePlatformProvider.overrideWithValue(activePlatform),
                      ],
                      child: const MusicPage.explore(startInSearch: true),
                    ),
                  );
                },
              ),
            ),
            AppBarActionButton(
              data: IconButtonData(
                glyph: AppGlyphs.refresh,
                tooltip: '刷新',
                isLoading: _busy,
                onPressed: _reload,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// One amount drives the label and the sleeve. It has no dependency on
/// seek, volume or sheet motion; their gesture arenas stay independent.
class _RecordSwipe extends SpringValue {
  _RecordSwipe(this.player, TickerProvider vsync)
    : super(
        vsync: vsync,
        value: 0,
        spring: const SpringSpec(176, .68),
        epsilon: .05,
      );

  final PlayerController player;
  int? _epoch;
  double _start = 0;

  void begin(DragStartDetails event) {
    _epoch = player.timeline.epoch;
    _start = value;
    jumpTo(_start);
  }

  void move(DragUpdateDetails event) {
    if (_epoch != null) jumpTo(value + event.delta.dx);
  }

  void cancel() {
    if (_epoch == null) return;
    _epoch = null;
    settle(0, velocity: 0);
  }

  void release(DragEndDetails event) {
    if (_epoch == null) return;
    final current = _epoch == player.timeline.epoch;
    _epoch = null;
    final velocity = event.primaryVelocity ?? 0;
    final distance = value - _start;
    final projected = distance + .09 * velocity;
    if (current && distance.abs() >= 10 && projected.abs() > 66) {
      HapticFeedback.lightImpact();
      if (projected < 0) {
        player.next();
      } else {
        player.previous(restartIfPlayed: false);
      }
    }
    settle(0, velocity: velocity.clamp(-1250, 1250));
  }
}

class _RecordHandle extends StatelessWidget {
  const _RecordHandle({
    required this.motion,
    required this.child,
    this.sleeve = false,
    this.travel = 10,
  });
  final _RecordSwipe motion;
  final Widget child;
  final bool sleeve;
  final double travel;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerCancel: (_) => motion.cancel(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: motion.begin,
        onHorizontalDragUpdate: motion.move,
        onHorizontalDragEnd: motion.release,
        onHorizontalDragCancel: motion.cancel,
        child: AnimatedBuilder(
          animation: motion,
          child: child,
          builder: (context, child) {
            final amount = reduced
                ? 0.0
                : motion.value / (motion.value.abs() + 80);
            return Transform.translate(
              transformHitTests: false,
              offset: Offset(amount * travel, 0),
              child: sleeve
                  ? Transform.rotate(
                      angle: amount * .048,
                      child: Transform.scale(
                        scale: 1 - .085 * amount.abs(),
                        child: child,
                      ),
                    )
                  : child,
            );
          },
        ),
      ),
    );
  }
}

class _BreathingArtwork extends StatelessWidget {
  const _BreathingArtwork({
    required this.track,
    required this.side,
    required this.radius,
    required this.compact,
    required this.isPlaying,
    required this.onTap,
  });

  final Track track;
  final double side, radius, compact;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SpringBuilder(
        value: isPlaying ? 1.0 : .89 + .11 * compact,
        spring: Springs.lively,
        builder: (context, scale, child) {
          final spread = ((scale - .89) / .11).clamp(0.0, 1.0);
          return Transform.scale(
            scale: scale,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: AppShape.all(radius),
                shadows: [
                  BoxShadow(
                    color: const Color(0xff000000).withValues(
                      alpha: (.24 + .14 * spread) * (1 - compact * .85),
                    ),
                    blurRadius: 22 + 22 * spread,
                    offset: Offset(0, 10 + 10 * spread),
                  ),
                ],
              ),
              child: child,
            ),
          );
        },
        child: ClipRSuperellipse(
          borderRadius: BorderRadius.circular(radius),
          child: MusicArtwork.network(
            track.resizedCover(512),
            width: side,
            height: side,
            placeholder: const ColoredBox(
              color: Color(0x33FFFFFF),
              child: Center(
                child: GlyphIcon(
                  MusicGlyphs.musicNote,
                  size: 36,
                  color: Color(0x88FFFFFF),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlowingInlineBar extends StatefulWidget {
  const _GlowingInlineBar({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_GlowingInlineBar> createState() => _GlowingInlineBarState();
}

class _GlowingInlineBarState extends State<_GlowingInlineBar> {
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = math.max(1.0, constraints.maxWidth);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _active = true),
          onTapCancel: () => setState(() => _active = false),
          onTapUp: (d) {
            widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0));
            setState(() => _active = false);
          },
          onHorizontalDragStart: (d) {
            setState(() => _active = true);
            widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0));
          },
          onHorizontalDragUpdate: (d) =>
              widget.onChanged((d.localPosition.dx / w).clamp(0.0, 1.0)),
          onHorizontalDragEnd: (_) => setState(() => _active = false),
          onHorizontalDragCancel: () => setState(() => _active = false),
          child: SizedBox(
            height: 24,
            child: SpringBuilder(
              value: _active ? 1.0 : 0.0,
              spring: Springs.lively,
              builder: (context, swell, _) => CustomPaint(
                painter: _GlowingTrackPainter(
                  ratio: widget.value.clamp(0.0, 1.0),
                  swell: swell.clamp(0.0, 1.2),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GlowingTrackPainter extends CustomPainter {
  const _GlowingTrackPainter({required this.ratio, required this.swell});

  final double ratio;
  final double swell;

  @override
  void paint(Canvas canvas, Size size) {
    final trackH = 5.2 + 5.6 * swell;
    final cy = size.height / 2.0;
    final radius = Radius.circular(trackH / 2.0);
    final trackRect = Rect.fromLTWH(0, cy - trackH / 2.0, size.width, trackH);

    // Translucent glass groove
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = const Color(0x38FFFFFF),
    );

    final fillW = math.max(trackH, size.width * ratio);
    if (ratio > 0.002) {
      final fillRect = Rect.fromLTWH(0, cy - trackH / 2.0, fillW, trackH);

      canvas.drawCircle(
        Offset(fillW, cy),
        4.4 + 2 * swell,
        Paint()..color = const Color(0xFFFFFFFF),
      );
      // Optical halo glow when pressed/dragged
      if (swell > 0.02) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(fillRect, radius),
          Paint()
            ..color = Color.fromRGBO(255, 255, 255, (0.42 * swell).clamp(0, 1))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
      }

      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, radius),
        Paint()
          ..color = Color.fromRGBO(
            255,
            255,
            255,
            (0.84 + 0.16 * swell).clamp(0.0, 1.0),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GlowingTrackPainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.swell != swell;
}

class _GlassCircleButton extends StatefulWidget {
  const _GlassCircleButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.color = const Color(0xFFFFFFFF),
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;
  final Color color;

  @override
  State<_GlassCircleButton> createState() => _GlassCircleButtonState();
}

class _GlassCircleButtonState extends State<_GlassCircleButton> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: ElasticPress(
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Plate(
            radius: null,
            isPressed: _pressed,
            padding: EdgeInsets.zero,
            tintOverride: const Color(0x38202028),
            child: SizedBox.square(
              dimension: 40,
              child: Center(
                child: ChangingGlyph(
                  widget.glyph,
                  size: 19,
                  color: widget.color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryOpticalPlayButton extends StatefulWidget {
  const _PrimaryOpticalPlayButton({
    required this.isPlaying,
    required this.isLoading,
    required this.diameter,
    required this.activeRadius,
    required this.fill,
    required this.foreground,
    required this.onPressed,
  });

  final bool isPlaying;
  final bool isLoading;
  final double diameter, activeRadius;
  final Color fill, foreground;
  final VoidCallback onPressed;

  @override
  State<_PrimaryOpticalPlayButton> createState() =>
      _PrimaryOpticalPlayButtonState();
}

class _PrimaryOpticalPlayButtonState extends State<_PrimaryOpticalPlayButton> {
  var _pressed = false;
  bool _busy = false;
  late bool _playing;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _playing = widget.isPlaying;
    _syncTransport();
  }

  @override
  void didUpdateWidget(_PrimaryOpticalPlayButton old) {
    super.didUpdateWidget(old);
    _syncTransport();
  }

  void _syncTransport() {
    if (!widget.isLoading) {
      _delay?.cancel();
      _delay = null;
      _playing = widget.isPlaying;
      _busy = false;
    } else {
      // Resolving a cached source shouldn't flash a spinner and change the
      // shape of the button twice while skipping between playing tracks.
      _delay ??= Timer(const Duration(milliseconds: 180), () {
        if (mounted && widget.isLoading) setState(() => _busy = true);
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _busy ? '正在加载' : (_playing ? '暂停' : '播放'),
      child: ElasticPress(
        child: GestureDetector(
          onTapDown: (_) => setState(() => _pressed = true),
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: (_) => setState(() => _pressed = false),
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onPressed();
          },
          child: SpringBuilder(
            value: _playing ? 1 : 0,
            spring: Springs.layout,
            builder: (context, value, _) {
              final p = value.clamp(0.0, 1.0);
              return Plate(
                radius: ui.lerpDouble(
                  widget.diameter * .5,
                  widget.activeRadius,
                  p,
                ),
                isPressed: _pressed,
                padding: EdgeInsets.zero,
                tintOverride: widget.fill.withValues(alpha: .90),
                opaqueColor: widget.fill,
                child: SizedBox.square(
                  dimension: widget.diameter,
                  child: Center(
                    child: SpringSwap(
                      resizes: false,
                      alignment: Alignment.center,
                      child: _busy
                          ? ActivityIndicator(
                              size: 26,
                              color: widget.foreground,
                            )
                          : CustomPaint(
                              key: const ValueKey('play-pause-symbol'),
                              size: Size.square(widget.diameter * .44),
                              painter: _PlaybackSymbol(p, widget.foreground),
                            ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Two round-joined shapes share an edge at rest and separate into Pause.
/// The button outline and the glyph use exactly the same spring coordinate.
class _PlaybackSymbol extends CustomPainter {
  const _PlaybackSymbol(this.progress, this.ink);
  final double progress;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final p = progress;
    double mix(double a, double b) => a + (b - a) * p;
    final paint = Paint()
      ..color = ink
      ..strokeWidth = 2.1
      ..strokeJoin = StrokeJoin.round;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    void segment(double x0, double x1, double a, double b) {
      final path = Path()
        ..moveTo(x0, 12 - a)
        ..lineTo(x1, 12 - b)
        ..lineTo(x1, 12 + b)
        ..lineTo(x0, 12 + a)
        ..close();
      canvas.drawPath(path, paint..style = PaintingStyle.fill);
      canvas.drawPath(path, paint..style = PaintingStyle.stroke);
    }

    segment(mix(6, 5.8), mix(12, 8.9), mix(7.8, 7), mix(4.45, 7));
    segment(mix(12, 15.1), mix(20, 18.2), mix(4.45, 7), mix(0, 7));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PlaybackSymbol old) =>
      old.progress != progress || old.ink != ink;
}

class _TransportGlowIcon extends StatelessWidget {
  const _TransportGlowIcon({
    required this.glyph,
    required this.size,
    required this.boxSize,
    required this.tooltip,
    required this.onPressed,
    this.alpha = 1.0,
    this.active,
    this.ink = const Color(0xffffffff),
  });

  final Glyph glyph;
  final double size;
  final double boxSize;
  final String tooltip;
  final VoidCallback onPressed;
  final double alpha;
  final bool? active;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: active,
      child: Tooltip(
        message: tooltip,
        child: ElasticPress(
          maxGrowth: active == null ? 8 : 6,
          child: ElasticHover(
            child: PressSurface(
              fill: const Color(0x00000000),
              shape: AppShape.circle,
              inkColor: ink.withValues(alpha: .22),
              onPressed: () {
                if (active != null) HapticFeedback.selectionClick();
                onPressed();
              },
              child: SizedBox.square(
                dimension: boxSize,
                child: SpringBuilder(
                  value: active == true ? 1 : 0,
                  spring: Springs.layout,
                  builder: (context, amount, _) {
                    final p = amount.clamp(0.0, 1.0);
                    return Center(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          color: ink.withValues(alpha: .20 * p),
                          shape: AppShape.all(
                            ui.lerpDouble(
                              FlowRadius.row,
                              FlowRadius.thumbnail,
                              p,
                            )!,
                          ),
                        ),
                        child: SizedBox.square(
                          dimension: boxSize * .81,
                          child: Center(
                            child: ChangingGlyph(
                              glyph,
                              size: size,
                              color: ink.withValues(
                                alpha: alpha + (1 - alpha) * p,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpokenSeekButton extends StatefulWidget {
  const _SpokenSeekButton({
    super.key,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.forward = true,
    this.ink = const Color(0xffffffff),
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;
  final bool forward;
  final Color ink;

  @override
  State<_SpokenSeekButton> createState() => _SpokenSeekButtonState();
}

class _SpokenSeekButtonState extends State<_SpokenSeekButton>
    with SingleTickerProviderStateMixin {
  late final SpringValue _kick = SpringValue(
    vsync: this,
    value: 0.0,
    spring: Springs.lively,
    epsilon: 0.0015,
  );

  @override
  void dispose() {
    _kick.dispose();
    super.dispose();
  }

  void _trigger() {
    HapticFeedback.selectionClick();
    if (!MediaQuery.disableAnimationsOf(context)) {
      final dir = widget.forward ? 1.0 : -1.0;
      _kick.settle(
        0.0,
        velocity: (_kick.velocity + dir * 6.8).clamp(-14.0, 14.0),
      );
    }
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip,
        child: ElasticPress(
          maxGrowth: 9,
          child: ElasticHover(
            child: PressSurface(
              fill: const Color(0x00000000),
              shape: AppShape.circle,
              inkColor: widget.ink.withValues(alpha: .22),
              onPressed: _trigger,
              child: SizedBox.square(
                dimension: 42,
                child: AnimatedBuilder(
                  animation: _kick,
                  builder: (context, child) {
                    final impulse = _kick.value.clamp(-0.42, 0.42);
                    return Transform.translate(
                      offset: Offset(impulse * 7.0, 0),
                      child: Transform.rotate(
                        angle: impulse * 0.42,
                        child: Transform.scale(
                          scale: 1.0 + impulse.abs() * 0.22,
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: Center(
                    child: Text(
                      widget.label,
                      style: TextStyle(
                        color: widget.ink.withValues(alpha: .88),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.3,
                        fontFeatures: const [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin optical LiquidGlass PopupMenu for switching AudioQualityLevel (and
/// spoken playback speed when playing Ximalaya content).
class _OpticalQualityMenuButton extends ConsumerWidget {
  const _OpticalQualityMenuButton({
    required this.compact,
    required this.playback,
    required this.controller,
  });

  final bool compact;
  final PlaybackState playback;
  final PlayerController controller;

  static const _spokenQualities = [
    (AudioQualityLevel.exhigh, '高清', '128k'),
    (AudioQualityLevel.higher, '较高', '64k'),
    (AudioQualityLevel.standard, '标准', '32k'),
  ];

  static String _formatRate(double rate) {
    final fixed = rate.toStringAsFixed(2);
    if (fixed.endsWith('00')) return '${rate.toStringAsFixed(1)}x';
    if (fixed.endsWith('0')) return '${rate.toStringAsFixed(1)}x';
    return '${fixed}x';
  }

  static AudioQualityLevel _normalizedSpokenQuality(AudioQualityLevel q) =>
      switch (q) {
        AudioQualityLevel.standard => AudioQualityLevel.standard,
        AudioQualityLevel.higher => AudioQualityLevel.higher,
        _ => AudioQualityLevel.exhigh,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spoken = playback.isSpokenTrack;
    final rawQuality =
        playback.streamInfo?.quality ??
        ref.watch<AudioQualityLevel>(
          appSettingsProvider.select((s) => s.preferredQuality),
        );
    final currentQuality = spoken
        ? _normalizedSpokenQuality(rawQuality)
        : rawQuality;

    final sleepSuffix = playback.sleepStopAfterCurrent
        ? ' · 播完停'
        : (playback.sleepRemainingMinutes != null
              ? ' · ${playback.sleepRemainingMinutes}m'
              : '');
    final modeSuffix = switch (playback.repeatMode) {
      PlaybackRepeatMode.repeatOne => ' · 单曲循环',
      PlaybackRepeatMode.sequential => ' · 顺序',
      PlaybackRepeatMode.shuffle when spoken => ' · 随机',
      _ => '',
    };
    final activeSuffix = sleepSuffix.isNotEmpty ? sleepSuffix : modeSuffix;

    final String fullLabel;
    final String badge;
    if (spoken) {
      final rateLabel = _formatRate(playback.playbackRate);
      final qText =
          playback.streamInfo?.badgeText ??
          switch (currentQuality) {
            AudioQualityLevel.standard => '标准 32k',
            AudioQualityLevel.higher => '较高 64k',
            _ => '高清 128k',
          };
      fullLabel = '$qText · $rateLabel$activeSuffix';
      badge = compact
          ? '$rateLabel$activeSuffix'
          : (activeSuffix.isNotEmpty ? '$rateLabel$activeSuffix' : fullLabel);
    } else {
      final baseLabel =
          playback.streamInfo?.badgeText ??
          (currentQuality == AudioQualityLevel.hires
              ? 'Hi-Res'
              : '${currentQuality.label} ${currentQuality.badge}');
      fullLabel = '$baseLabel$sleepSuffix';
      badge = (compact && currentQuality != AudioQualityLevel.hires) ||
              playback.hasSleepTimer
          ? '${currentQuality.badge}$sleepSuffix'
          : fullLabel;
    }

    return PopupAnchor(
      durationScale: Springs.menuDurationScale,
      targetBuilder: (open) => Semantics(
        label: spoken ? '音质与倍速 $fullLabel' : '播放音质 $fullLabel',
        button: true,
        onTap: open,
        excludeSemantics: true,
        child: ElasticPress(
          child: GestureDetector(
            onTap: open,
            child: Plate(
              radius: null,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              tintOverride: const Color(0x38202028),
              child: SpringSize(
                axis: Axis.horizontal,
                alignment: Alignment.center,
                child: ChangingText(
                  badge,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      popupBuilder: (_) => PopupMenu(
        items: [
          if (spoken) ...[
            for (final (q, label, br) in _spokenQualities)
              PopupMenuItem(
                label: '音质 · $label ($br)',
                checked: q == currentQuality,
                onPressed: () => controller.switchQuality(q),
              ),
            for (final r in spokenPlaybackRates)
              PopupMenuItem(
                label: '倍速 · ${_formatRate(r)}',
                checked: (r - playback.playbackRate).abs() < 0.01,
                onPressed: () => controller.setPlaybackRate(r),
              ),
          ] else ...[
            for (final q in AudioQualityLevel.values.reversed)
              PopupMenuItem(
                label: '${q.label} · ${q.badge}',
                checked: q == currentQuality,
                onPressed: () => controller.switchQuality(q),
              ),
          ],
          for (final mode in const [
            PlaybackRepeatMode.loopAll,
            PlaybackRepeatMode.repeatOne,
            PlaybackRepeatMode.sequential,
            PlaybackRepeatMode.shuffle,
          ])
            PopupMenuItem(
              label: '模式 · ${mode.label}',
              checked: playback.repeatMode == mode,
              onPressed: () => controller.setRepeatMode(mode, announce: true),
            ),
          if (playback.hasSleepTimer)
            PopupMenuItem(
              label: '睡眠 · 关闭定时',
              onPressed: () => controller.setSleepTimer(),
            ),
          PopupMenuItem(
            label: spoken ? '睡眠 · 播完本集暂停' : '睡眠 · 播完当前暂停',
            checked: playback.sleepStopAfterCurrent,
            onPressed: () => controller.setSleepTimer(stopAfterCurrent: true),
          ),
          for (final mins in const [15, 30, 45, 60])
            PopupMenuItem(
              label: '睡眠 · $mins 分钟',
              checked:
                  !playback.sleepStopAfterCurrent &&
                  playback.sleepRemainingMinutes == mins,
              onPressed: () => controller.setSleepTimer(minutes: mins),
            ),
        ],
      ),
    );
  }
}

/// Uses the actual dock interaction. The compact layout is for the right
/// column in landscape, where it must fit above the synchronized lyrics.
class _PlaybackNavigation extends StatelessWidget {
  const _PlaybackNavigation({
    required this.selectedIndex,
    required this.items,
    required this.onSelect,
    this.compact = false,
  });
  final int selectedIndex;
  final List<(Glyph, String)> items;
  final ValueChanged<int> onSelect;
  final bool compact;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FloatingNavigationBar(
      compact: compact,
      destinations: [
        for (final (glyph, label) in items)
          NavigationDockDestination(glyph: glyph, label: label),
      ],
      selectedIndex: selectedIndex,
      onSelected: onSelect,
    ),
  );
}
