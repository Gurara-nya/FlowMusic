import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'spring.dart';

/// One link per physical tile. The same collection can appear several times
/// without duplicate Hero tags. An off-screen source is allowed to disappear.
class ArtworkLink {
  final source = GlobalKey(debugLabel: 'artwork-origin');
  bool _horizontal = false;

  Rect? rect(RenderBox ancestor, {bool pressed = false}) {
    final box = source.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        !box.attached ||
        !box.hasSize ||
        box.size.isEmpty) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(ancestor),
      pressed ? ElasticPress.paintBoundsOf(box) : Offset.zero & box.size,
    );
    return rect.isFinite && !rect.isEmpty ? rect : null;
  }
}

class ArtworkScope extends InheritedWidget {
  const ArtworkScope({
    super.key,
    required this.link,
    required this.childIsSource,
    required super.child,
  });
  final ArtworkLink link;
  final bool childIsSource;
  @override
  bool updateShouldNotify(ArtworkScope oldWidget) =>
      link != oldWidget.link || childIsSource != oldWidget.childIsSource;
}

/// The sleeve travels outside both scroll views and stays aligned to the
/// page until the caption and buttons have finished fading.
class ArtworkHero extends StatelessWidget {
  const ArtworkHero({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ArtworkScope>();
    if (scope == null) return child;
    final navigator = Navigator.of(context);
    return Hero(
      key: scope.childIsSource ? scope.link.source : null,
      tag: scope.link,
      // The live cover in the overlay and the sheet beneath it use one
      // coordinate system. Use the raw route fraction even on a diversion.
      curve: Curves.linear,
      reverseCurve: Curves.linear,
      createRectTween: (begin, end) {
        final view = navigator.context.findRenderObject();
        if (begin == null ||
            end == null ||
            view is! RenderBox ||
            !view.hasSize) {
          return RectTween(begin: begin, end: end);
        }
        return _CoverFlight(
          begin: begin,
          end: end,
          returning: scope.childIsSource,
          size: view.size,
          horizontal: scope.link._horizontal,
        );
      },
      transitionOnUserGestures: true,
      flightShuttleBuilder: (_, animation, direction, from, to) {
        final enters = direction == HeroFlightDirection.push;
        final small = ((enters ? from : to).widget as Hero).child;
        final large = ((enters ? to : from).widget as Hero).child;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final p = animation.value.clamp(0.0, 1.0);
            return Stack(
              key: const ValueKey('collection-flying-sleeve'),
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                // One frame stays opaque while its counterpart is blending.
                Fade(
                  opacity:
                      1 -
                      Curves.easeInOut.transform(((p - .65) / .35).clamp(0, 1)),
                  child: small,
                ),
                Fade(
                  opacity: Curves.easeInOut.transform((p / .65).clamp(0, 1)),
                  child: large,
                ),
              ],
            );
          },
        );
      },
      child: child,
    );
  }
}

/// One release curve for collections, whether opened from a physical
/// sleeve, a 3D carousel or a text-only library entry.
class CollectionRoute<T> extends CardPageRoute<T> {
  CollectionRoute({required super.builder});

  static final _openTravel = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 96,
    ratio: .76,
  );

  static final _closeTravel = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 86,
    ratio: .78,
  );

  @override
  SpringDescription get openSpring => _openTravel;
  @override
  SpringDescription get closeSpring => _closeTravel;
  @override
  SpringDescription get dragBackReleaseSpring => _openTravel;
  @override
  bool get dragBackStopsAtEdge => true;

  @override
  double get openLaunchSpeed => 0;
  @override
  double get closeLaunchSpeed => 0;
  @override
  bool get recedesCovered => true;
  @override
  bool get dragBackDownward => true;
  @override
  Offset dragBackTargetOf(Offset translation) => super.dragBackTargetOf(
    dragBackAxis == Axis.vertical
        ? Offset(
            translation.dy *
                dragBackExtent.width /
                math.max(1, dragBackExtent.height * .74),
            0,
          )
        : translation,
  );

  @override
  bool dragBackPops(Offset translation, Offset velocity) =>
      dragBackAxis == Axis.vertical
      ? translation.dy > 26 &&
            translation.dy + .20 * velocity.dy > dragBackExtent.height * .25
      : super.dragBackPops(translation, velocity);

  @override
  Future<void>? settleDragBack({
    required bool pops,
    required Offset velocity,
  }) => super.settleDragBack(
    pops: pops,
    velocity: dragBackAxis == Axis.vertical
        ? Offset(
            velocity.dy.clamp(
                  -dragBackExtent.height * .85,
                  dragBackExtent.height * .85,
                ) *
                dragBackExtent.width /
                math.max(1, dragBackExtent.height * .74),
            0,
          )
        : velocity,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => dragBackDetector(
    AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final gap = 1 - animation.value.clamp(0.0, 1.0);
        final horizontal = isDragBackActive && dragBackAxis == Axis.horizontal;
        return FractionalTranslation(
          translation: horizontal ? Offset(gap, 0) : Offset(0, .84 * gap),
          child: Transform.scale(
            scale: 1 - .06 * gap,
            child: ClipRSuperellipse(
              borderRadius: BorderRadius.circular(38 * gap),
              clipBehavior: gap == 0 ? Clip.none : Clip.antiAlias,
              child: Fade(
                opacity: (1 - gap * gap * gap).clamp(0.0, 1.0),
                child: RepaintBoundary(child: child!),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Keep Prism's spring and drag-back recognizer, and use one geometric path
/// for entering, dismissing, and turning back. The body is laid out at its
/// destination size throughout. The transform and mask move together.
class ArtworkRoute extends CollectionRoute<void> {
  ArtworkRoute({
    required this.link,
    required this.start,
    required this.radius,
    required WidgetBuilder detail,
  }) : super(
         builder: (context) => ArtworkScope(
           link: link,
           childIsSource: false,
           child: detail(context),
         ),
       );

  final ArtworkLink link;
  final Rect start;
  final double radius;
  Rect? _returnTo;

  @override
  void didStartDragBack() {
    super.didStartDragBack();
    link._horizontal = dragBackAxis == Axis.horizontal;
  }

  @override
  void didEndDragBack() {
    link._horizontal = false;
    super.didEndDragBack();
  }

  // The app bar is part of this surface. Do not run a separate toolbar
  // arrival animation when async detail data adds its search affordance.
  @override
  BarItemsMotion computeBarItems() {
    final t = animation!.value.clamp(0.0, 1.0);
    if (t == 1) return super.computeBarItems();
    return (
      lifted: false,
      moving: false,
      shown: t > 0,
      tracking: Curves.easeInOut.transform(((t - .38) / .62).clamp(0.0, 1.0)),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return dragBackDetector(
      LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (context, child) {
              final p = animation.value.clamp(0.0, 1.0);
              if (p == 1) {
                final view = navigator?.context.findRenderObject();
                if (view is RenderBox) _returnTo = link.rect(view) ?? _returnTo;
              }
              final flight = _PageFlight(p, size, link._horizontal);
              final outline = flight.fromTile(
                _returnTo ?? start,
                Offset.zero & size,
              );
              return ClipRSuperellipse(
                clipBehavior: p == 1 ? Clip.none : Clip.antiAlias,
                clipper: _ArtMask(outline, radius * (1 - p)),
                child: Fade(
                  opacity: flight.background,
                  child: ColoredBox(
                    color: SurfaceLevel.page.colorOf(
                      Theme.of(context).colorScheme,
                    ),
                    child: Transform.translate(
                      offset: flight.offset,
                      child: Transform.scale(
                        scale: flight.scale,
                        alignment: Alignment.topLeft,
                        child: Fade(
                          opacity: flight.content,
                          child: RepaintBoundary(child: child),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// A drag first moves the intact page, including the header and toolbar.
/// The outline can only contract past text once that text has faded away.
class _PageFlight {
  const _PageFlight(this.progress, this.size, this.horizontal);
  final double progress;
  final Size size;
  final bool horizontal;

  static const _join = .55;
  double during(double a, double b) {
    final u = ((progress - a) / (b - a)).clamp(0.0, 1.0);
    return u * u * (3 - 2 * u);
  }

  double get content => during(_join, .95);
  double get background => during(.06, _join);
  double get scale => 1 - (horizontal ? .095 : .175) * (1 - progress);
  Offset get offset => horizontal
      ? Offset(
          .71 * size.width * (1 - progress),
          size.height * (1 - scale) * .5,
        )
      : Offset(
          size.width * (1 - scale) * .5,
          .50 * size.height * (1 - progress),
        );

  Rect fromTile(Rect source, Rect destination) {
    final placed =
        (offset + destination.topLeft * scale) & (destination.size * scale);
    return Rect.lerp(source, placed, during(0, _join))!;
  }
}

class _CoverFlight extends RectTween {
  _CoverFlight({
    required super.begin,
    required super.end,
    required this.size,
    required this.returning,
    required this.horizontal,
  });
  final bool returning, horizontal;
  final Size size;

  @override
  Rect lerp(double t) {
    final flight = _PageFlight(
      (returning ? 1 - t : t).clamp(0.0, 1.0),
      size,
      horizontal,
    );
    return flight.fromTile(
      returning ? end! : begin!,
      returning ? begin! : end!,
    );
  }
}

class _ArtMask extends CustomClipper<RSuperellipse> {
  const _ArtMask(this.bounds, this.radius);
  final Rect bounds;
  final double radius;

  @override
  RSuperellipse getClip(Size size) =>
      RSuperellipse.fromRectAndRadius(bounds, Radius.circular(radius));

  @override
  bool shouldReclip(_ArtMask old) =>
      old.bounds != bounds || old.radius != radius;
}
