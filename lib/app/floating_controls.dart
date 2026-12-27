import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../ui/ui.dart';
import '../widgets/mini_player_dock.dart';

/// The pages and both bars occupy a single viewport. The footer reports
/// the same geometry to scroll padding and hit testing as it draws.
class FloatingControls extends StatefulWidget {
  const FloatingControls({
    super.key,
    required this.child,
    required this.mobile,
    required this.hasTrack,
    required this.depth,
    required this.navigation,
  });
  final Widget child, navigation;
  final bool mobile, hasTrack;
  final ValueListenable<double> depth;

  @override
  State<FloatingControls> createState() => _FloatingControlsState();
}

class _FloatingControlsState extends State<FloatingControls> {
  final _expansion = ValueNotifier<double>(0);
  final _covering = SnapshotController();

  @override
  void dispose() {
    _covering.dispose();
    _expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showDock = widget.mobile && !keyboard;
    final showPlayer = widget.hasTrack && !keyboard;
    return ValueListenableBuilder<double>(
      valueListenable: widget.depth,
      child: MediaQuery.removePadding(
        context: context,
        removeLeft: !widget.mobile,
        removeBottom: true,
        child: ValueListenableBuilder<double>(
          valueListenable: _expansion,
          builder: _underlay,
          child: widget.child,
        ),
      ),
      builder: (context, depth, scene) => SpringBuilder(
        value: showDock ? 1 : 0,
        spring: Springs.size,
        child: scene,
        builder: (context, share, scene) => SpringBuilder(
          value: showPlayer ? 1 : 0,
          spring: Springs.size,
          child: scene,
          builder: (context, raised, scene) => _stack(
            context,
            scene!,
            interactive: showPlayer,
            depth: depth,
            navShare: share.clamp(0.0, 1.0),
            playerShare: raised.clamp(0.0, 1.0),
          ),
        ),
      ),
    );
  }

  // Only the non-interactive page behind a moving player is retained.
  // Both endpoints release the image. The sleeve and lenses stay live.
  Widget _underlay(BuildContext context, double t, Widget? child) {
    _covering.allowSnapshotting =
        ui.ImageFilter.isShaderFilterSupported && t > 0 && t < 1;
    final exit = Curves.easeInOut.transform(((t - .75) / .25).clamp(0.0, 1.0));
    return TickerMode(
      enabled: exit < 1,
      child: ExcludeFocus(
        excluding: t > .1,
        child: Fade.content(
          opacity: 1 - exit,
          child: IgnorePointer(
            ignoring: t > 0,
            child: SnapshotWidget(
              controller: _covering,
              mode: SnapshotMode.permissive,
              autoresize: true,
              child: LiquidGlassHost(
                enabled: LiquidGlassScope.of(context),
                child: child!,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stack(
    BuildContext context,
    Widget scene, {
    required double depth,
    required double navShare,
    required double playerShare,
    required bool interactive,
  }) {
    final reveal = navShare * (1 - depth).clamp(0.0, 1.0);
    final safe = MediaQuery.paddingOf(context).bottom;
    final tail = safe * (1 - playerShare) * (1 - reveal);
    final inset =
        NavigationDock.extentOf(context) * reveal +
        PersistentMiniPlayerHost.insetOf(context, reveal) * playerShare +
        tail;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        BottomInsetScope(inset: inset, child: scene),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: inset + 24,
          child: ValueListenableBuilder<double>(
            valueListenable: _expansion,
            builder: (context, t, child) =>
                Offstage(offstage: t >= 1, child: child),
            child: _ScrollEdge(amount: math.max(reveal, playerShare)),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: LiquidGlassGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PersistentMiniPlayerHost(
                  hasTrack: widget.hasTrack,
                  visible: interactive,
                  share: playerShare,
                  dockShare: reveal,
                  leadingShare: navShare,
                  onExpansion: (v) => _expansion.value = v,
                ),
                SizedBox(height: tail),
                _navigation(reveal),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _navigation(double reveal) => Align(
    heightFactor: reveal,
    alignment: Alignment.topCenter,
    child: Offstage(
      offstage: reveal == 0,
      child: ValueListenableBuilder<double>(
        valueListenable: _expansion,
        builder: (context, open, child) {
          final t = Curves.easeInOut.transform((open / .58).clamp(0.0, 1.0));
          return IgnorePointer(
            ignoring: reveal < .9 || open > 0,
            child: Fade(
              opacity: reveal * (1 - t),
              child: Transform.translate(
                offset: Offset(0, 56 * t),
                child: child,
              ),
            ),
          );
        },
        child: SafeArea(top: false, bottom: false, child: widget.navigation),
      ),
    ),
  );
}

/// A single falloff across the two bars. The tint is strongest immediately
/// at the reading edge and behind system buttons, leaving color under glass.
class _ScrollEdge extends StatelessWidget {
  const _ScrollEdge({required this.amount});
  final double amount;

  @override
  Widget build(BuildContext context) {
    final solid = !LiquidGlassScope.of(context);
    final surface = SurfaceLevel.page.colorOf(context.colorScheme);
    final safe = MediaQuery.paddingOf(context).bottom;
    // Keep the inter-bar space transparent. A rectangular BackdropFilter
    // creates a visible sharp-to-blurred seam as artwork scrolls past.
    // Each lens supplies its own local optical blur and contrast.
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) {
          final foot = (1 - safe / math.max(1, box.maxHeight)).clamp(.1, 1.0);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [
                  0,
                  .11 * foot,
                  .28 * foot,
                  .58 * foot,
                  .9 * foot,
                  foot,
                  foot + .39 * (1 - foot),
                  1,
                ],
                colors: [
                  for (final a in [
                    0.0,
                    .045,
                    .17,
                    .23,
                    .30,
                    safe > 0 ? .59 : .36,
                    safe > 0 ? .92 : .36,
                    safe > 0 ? .99 : .36,
                  ])
                    surface.withValues(
                      alpha: amount * (solid ? math.sqrt(a) : a),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
