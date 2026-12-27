import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/spoken/ximalaya_site.dart';
import '../features/spoken/spoken_dock.dart';
import '../features/player/now_playing_page.dart';
import '../features/player/player_layout.dart';
import '../ui/motion/motion.dart';
import '../ui/flow_geometry.dart';

/// Reserve just the dock's measured height. The glass, music and transport
/// stay in one overlay at all sizes; the list never owns an animated copy.
class PersistentMiniPlayerHost extends ConsumerWidget {
  const PersistentMiniPlayerHost({
    super.key,
    required this.visible,
    required this.share,
    required this.hasTrack,
    required this.dockShare,
    required this.leadingShare,
    required this.onExpansion,
  });

  final bool visible;
  final double share;
  static double insetOf(BuildContext context, double dockShare) =>
      4 + _height(context) + _gap(context, dockShare);
  static double _height(BuildContext context) =>
      DockLayout.heightFor(MediaQuery.textScalerOf(context).scale(16) / 16);
  static double _gap(BuildContext context, double dockShare) =>
      4 +
      (1 - dockShare) * math.max(7.0, MediaQuery.paddingOf(context).bottom + 4);
  final bool hasTrack;
  final double dockShare;
  final double leadingShare;
  final ValueChanged<double> onExpansion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browsing = ref.watch(spokenWindowProvider.select((s) => s.created));
    final safe = MediaQuery.paddingOf(context);
    final barHeight = _height(context);
    final gap = _gap(context, dockShare);
    // An empty portal below a desktop window loses its semantics
    // parent. The host still owns the first appearance animation.
    if (!hasTrack && share <= 0) return const SizedBox.shrink();
    return Align(
      // The portal anchor stays in the safe area while its paint glides
      // up from below. A keyboard may hide it without losing its state.
      alignment: Alignment.bottomCenter,
      heightFactor: share.clamp(0, 1),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          FlowGeometry.edge + safe.left * leadingShare,
          4,
          FlowGeometry.edge + safe.right,
          gap,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: FlowGeometry.maxDock),
          // ExpandingSurface owns an OverlayPortal above the page. Remove
          // it in the same frame as opening the web session. Holding the old
          // host in a paused fade leaves its controls on top of the browser.
          child: browsing
              ? SpokenDock(height: barHeight, share: share)
              : ExpandingSurface(
                  enabled: visible,
                  onChanged: onExpansion,
                  builder: (context, anchor, amount, toggle) {
                    final opacity = share.clamp(0.0, 1.0);
                    return TickerMode(
                      enabled: opacity > 0,
                      child: Offstage(
                        offstage: opacity == 0,
                        child: Fade(
                          opacity: opacity,
                          child: PlaybackSurface(
                            dock: anchor.translate(
                              0,
                              (barHeight + gap + 40) * (1 - opacity),
                            ),
                            expansion: amount,
                            onToggle: toggle,
                          ),
                        ),
                      ),
                    );
                  },
                  child: SizedBox(height: barHeight, width: double.infinity),
                ),
        ),
      ),
    );
  }
}
