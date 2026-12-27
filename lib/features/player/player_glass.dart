part of 'now_playing_page.dart';

/// The highlight and physical response have one clock. Moving the contact
/// while a press is settled updates only the light and the shared transform.
class _DockLight extends SpringValue {
  _DockLight(TickerProvider vsync)
    : super(vsync: vsync, value: 0, spring: const SpringSpec(420, .88));

  Offset center = Offset.zero;
  void follow(Offset? point, {required bool still}) {
    final changed = point != null && point != center;
    if (point != null) center = point;
    final intensity = point == null ? 0.0 : 1.0;
    if (still) {
      jumpTo(intensity);
    } else {
      target = intensity;
    }
    if (changed) notifyListeners();
  }
}

/// A raw listener shares the touch with the playhead, transport and artwork
/// recognizers. It never wins the arena or expands the player's hit area.
class _DockContact extends StatefulWidget {
  const _DockContact({
    required this.child,
    required this.rect,
    required this.expansion,
    required this.light,
  });
  final Widget child;
  final Rect rect;
  final double expansion;
  final _DockLight light;
  @override
  State<_DockContact> createState() => _DockContactState();
}

class _DockContactState extends State<_DockContact> {
  int? _id;
  void _begin(PointerDownEvent e) {
    if (_id != null ||
        widget.expansion > .16 ||
        !widget.rect.contains(e.localPosition)) {
      return;
    }
    _id = e.pointer;
    _track(e);
  }

  void _track(PointerEvent e) {
    if (!mounted || _id != e.pointer) return;
    final point = e.localPosition - widget.rect.topLeft;
    widget.light.follow(
      widget.expansion > .15
          ? null
          : Offset(
              point.dx.clamp(0.0, widget.rect.width),
              point.dy.clamp(0.0, widget.rect.height),
            ),
      still: MediaQuery.disableAnimationsOf(context),
    );
  }

  void _end(PointerEvent e) {
    if (!mounted || _id != e.pointer) return;
    _id = null;
    widget.light.follow(null, still: MediaQuery.disableAnimationsOf(context));
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final u = (widget.expansion / .16).clamp(0.0, 1.0);
    final weight = 1 - u * u * (3 - 2 * u);
    return Listener(
      onPointerDown: _begin,
      onPointerMove: _track,
      onPointerUp: _end,
      onPointerCancel: _end,
      child: ValueListenableBuilder<double>(
        valueListenable: widget.light,
        child: widget.child,
        builder: (context, amount, child) => Transform.scale(
          key: const ValueKey('player-contact'),
          origin: widget.rect.center,
          alignment: Alignment.topLeft,
          transformHitTests: false,
          scale: still ? 1 : 1 + .011 * amount.clamp(0.0, 1.0) * weight,
          child: child,
        ),
      ),
    );
  }
}

/// A single moving outline, anchored in overlay coordinates even on a
/// short screen where the controls scroll. Keep the fluid texture the
/// size of the viewport: expanding the mask must not stretch the art.
class _PlayerBackdrop extends StatelessWidget {
  const _PlayerBackdrop({
    required this.origin,
    required this.viewport,
    required this.flight,
    required this.contact,
    required this.onOpen,
    required this.backdrop,
  });
  final Rect origin;
  final Size viewport;
  final PlayerFlight flight;
  final _DockLight contact;
  final VoidCallback onOpen;
  final Widget backdrop;

  @override
  Widget build(BuildContext context) {
    final p = flight.progress;
    final bounds = flight.surface(origin, viewport);
    final radius = BorderRadius.circular(flight.surfaceRadius);
    final blend = flight.artworkBlend;
    // Don't lift the optical blur until the base is solid. Exposing the
    // raw list for even a single frame makes its small print flash back.
    final shade = flight.during(0, .45);
    final shadowShare = 1 - flight.during(.20, .45);
    final surface = context.colorScheme.brightness == Brightness.dark
        ? const Color(0xff202027)
        : const Color(0xfff5f6fa);
    final ground = Color.lerp(
      surface,
      const Color(0xff17171d),
      flight.during(.07, .46),
    )!;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (p > 0)
          Positioned.fill(
            child: LiquidGlassVeil(
              color: AlwaysStoppedAnimation(
                Color.fromRGBO(0, 0, 0, .42 * flight.during(0, .90)),
              ),
              child: const Listener(behavior: HitTestBehavior.opaque),
            ),
          ),
        Positioned.fromRect(
          key: const ValueKey('player-surface'),
          rect: bounds,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              IgnorePointer(
                ignoring: p > .72,
                child: ExcludeSemantics(
                  excluding: p > .35,
                  // Keep even the antialiased edge continuous. The base is
                  // already solid while the optical pass tapers away.
                  child: Fade(
                    opacity: 1 - flight.during(.45, .66),
                    child: _MiniPlayerGlass(
                      contact: contact,
                      onOpen: onOpen,
                      radius: radius,
                      shadowShare: shadowShare,
                      // A lens follows the mask over a single fixed sample
                      // region. Expanding an atlas on every move forces
                      // new GPU allocations, even over a static page.
                      hold: p == 0
                          ? null
                          : Rect.fromLTWH(
                              -bounds.left,
                              -bounds.top,
                              viewport.width,
                              viewport.height,
                            ),
                    ),
                  ),
                ),
              ),
              IgnorePointer(
                child: ClipRSuperellipse(
                  clipBehavior: p >= 1 ? Clip.none : Clip.antiAlias,
                  borderRadius: radius,
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      if (blend < 1 && shade > 0)
                        ColoredBox(color: ground.withValues(alpha: shade)),
                      Positioned(
                        key: const ValueKey('player-artwork-plane'),
                        top: -bounds.top,
                        left: -bounds.left,
                        width: viewport.width,
                        height: viewport.height,
                        child: Opacity(
                          key: const ValueKey('player-art-blend'),
                          opacity: blend,
                          child: TickerMode(
                            enabled: blend > 0,
                            child: backdrop,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The list itself passes behind this lens. The tint transmits the palette
/// beneath it, with local contrast protection when a bright cover goes by.
class _MiniPlayerGlass extends StatelessWidget {
  const _MiniPlayerGlass({
    required this.contact,
    required this.onOpen,
    required this.radius,
    required this.hold,
    required this.shadowShare,
  });
  final Rect? hold;
  final double shadowShare;
  final BorderRadius radius;
  final _DockLight contact;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final glass = LiquidGlassScope.of(context);
    final tone = Color.lerp(
      dark ? const Color(0xff27282e) : const Color(0xfff6f8fd),
      scheme.primary,
      dark ? .07 : .034,
    )!;
    final style = LiquidGlassStyle.floatingBar(
      scheme,
      tint: tone.withValues(alpha: dark ? .295 : .39),
    );
    final shadows = dockShadows(scheme);
    final shade = shadowShare == 1
        ? shadows
        : [
            for (final shadow in shadows)
              BoxShadow.lerp(null, shadow, shadowShare)!,
          ];
    return Semantics(
      label: '展开播放页',
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        child: ValueListenableBuilder<double>(
          valueListenable: contact,
          builder: (context, amount, child) {
            final t = amount.clamp(0.0, 1.0);
            return glass
                ? LiquidGlass(
                    style: style,
                    hold: hold,
                    borderRadius: radius,
                    shadows: shade,
                    glow: LiquidGlassGlow(
                      center: contact.center,
                      reach: 48 + 66 * (1 - t),
                      strength: t * (dark ? .135 : .20),
                      wash: .33,
                    ),
                    child: child,
                  )
                : DecoratedBox(
                    decoration: ShapeDecoration(
                      color: Color.lerp(tone, scheme.onSurface, t * .055),
                      shape: AppShape.all(radius.topLeft.x),
                      shadows: shade,
                    ),
                    child: child,
                  );
          },
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
