import 'dart:math' as math;
import 'dart:ui';

import '../../ui/flow_geometry.dart';

/// All player geometry is local to SafeArea. The controls are reserved first.
/// Interpolating these slots keeps the same artwork, lyric list and seek bar
/// mounted through tablet breakpoints, rotation and reversals.
class PlayerLayout {
  const PlayerLayout._({
    required this.art,
    required this.caption,
    required this.pane,
    required this.seek,
    required this.transport,
    required this.error,
    required this.quality,
    required this.volume,
    required this.bottomTabs,
    required this.topTabs,
    required this.compact,
    required this.stacked,
    required this.paneOpacity,
    required this.volumeOpacity,
    required this.transportScale,
  });
  final Rect art,
      caption,
      pane,
      seek,
      transport,
      error,
      quality,
      volume,
      bottomTabs,
      topTabs;
  final double compact, stacked, paneOpacity, volumeOpacity, transportScale;

  static bool isWide(Size size) =>
      size.width >= 720 ||
      (size.width >= 600 && size.height >= 820) ||
      (size.width >= 418 && size.width > size.height * 1.10);

  static bool isPortraitTablet(Size size) =>
      size.width >= 600 &&
      size.height >= 820 &&
      size.height > size.width * 1.14;

  /// Content height after removing all system safe areas. A compact
  /// landscape phone can fit both panes without a scroll-only transport.
  static double minimumHeight(bool wide, double scale) {
    final large = (scale - 1).clamp(0.0, .35);
    return wide ? 269 + 64 * large : 430 + 80 * large;
  }

  static double _badgeWidth(double w, double large) =>
      math.min(94 + 70 * large, math.max(56.0, w - 146 - 67 * (1 + large)));

  static bool compactQuality(Size size, double scale) {
    if (isWide(size)) return false;
    final large = (scale - 1).clamp(0.0, .35);
    return _badgeWidth(size.width, large) < 94 + 70 * large;
  }

  factory PlayerLayout.resolve({
    required Size size,
    required double textScale,
    required double split,
    required double panel,
    required double errorShare,
    double? tabletProgress,
  }) {
    final w = size.width, h = size.height;
    final large = (textScale - 1).clamp(0.0, .35);
    final rail = math.min(
      FlowGeometry.playerWidth,
      w - (w * .08).clamp(16.0, 36.0) * 2,
    );
    final inset = (w - rail) * .5;
    final titleH = 58 + 52 * large;
    final top = 60 + large * 16;
    final qWidth = _badgeWidth(w, large);
    final errorH = (39 + large * 30) * errorShare;
    final seekH = 52 + large * 16;
    final tabW = math.min(w - 2 * FlowGeometry.edge, 568.0);
    final tabH = 56 + 6 * _smooth(h, 470, 625) + large * 10;
    final tabs = Rect.fromLTWH((w - tabW) * .5, h - tabH - 11, tabW, tabH);
    final scale = ((h - 405) / 260).clamp(.82, 1.0);
    final buttonH = 66 * scale;
    final gap = ((h - 460) * .055).clamp(6.0, 22.0);
    final buttonY = tabs.top - gap - buttonH;
    final seekY = buttonY - gap * .6 - seekH;
    final titleY = seekY - errorH - gap - titleH;
    final artRoom = math.max(1.0, titleY - top - gap);
    final side = math.min(rail, artRoom);
    final artCenter = Rect.fromCenter(
      center: Offset(w * .5, top + artRoom * .5),
      width: side,
      height: side,
    );
    // A dedicated toolbar row keeps the three quality/search actions clear
    // of the compact caption, including at 135% text scale.
    final small = Rect.fromLTWH(
      inset,
      top + 6,
      FlowGeometry.thumb,
      FlowGeometry.thumb,
    );
    final cover = Rect.lerp(artCenter, small, panel)!;
    // Travel below the sleeve before settling to its right in the header.
    final intoHeader = _smooth(panel, .72, 1);
    final titleX = lerpDouble(
      inset,
      cover.right + 10,
      _smooth(panel, .32, .72),
    )!;
    final titleTop = lerpDouble(
      titleY,
      cover.bottom + 12,
      _smooth(panel, 0, .72),
    )!;
    final caption = Rect.fromLTWH(
      titleX,
      lerpDouble(titleTop, top + 2, intoHeader)!,
      math.max(1.0, w - titleX - inset),
      lerpDouble(titleH, 52, intoHeader)!,
    );
    Rect phone(double y, double height) =>
        Rect.fromLTWH((w - rail) / 2, y, rail, height);
    final phonePaneTop = top + 60;
    final phonePane = Rect.fromLTWH(
      0,
      phonePaneTop,
      w,
      math.max(1, seekY - phonePaneTop - errorH),
    );
    final phoneQuality = Rect.fromLTWH((w - qWidth) * .5, 9, qWidth, 42);

    // In wide mode, keep quality and volume in the same row below the
    // transport. Never slide a quality button across the cover on resize.
    final left = math.max(220 + 14 * _smooth(w, 432, 510), w * .47);
    final center = left * .5;
    final contentWidth = (left - 44).clamp(208.0, 424.0);
    Rect desktop(double y, double height) =>
        Rect.fromLTWH(center - contentWidth * .5, y, contentWidth, height);
    final relaxed = _smooth(h, 286, 364);
    final wideTitleH = lerpDouble(53 + 44 * large, titleH, relaxed)!;
    final wideSeekH = lerpDouble(43 + large * 13, seekH, relaxed)!;
    final volumeH = 42 + 2 * relaxed + 10 * _smooth(h, 380, 510);
    final wideGap = ((h - 300) * .05).clamp(3.0, 18.0);
    final wideScale = ((h - 130) / 340).clamp(.76, 1.0);
    final wideButtonH = 66 * wideScale;
    final footer = wideTitleH + wideSeekH + wideButtonH + wideGap * 2 + volumeH;
    final wideRoom = math.max(1.0, h - footer - wideGap * 2 - 22);
    final wideSide = math.min(
      wideRoom,
      math.min(_artWidth(left, wideRoom, contentWidth, h), h * .44),
    );
    final artY = (h - wideSide - footer - wideGap) * .5;
    final wideCover = Rect.fromLTWH(
      center - wideSide * .5,
      artY,
      wideSide,
      wideSide,
    );
    final wideTitle = desktop(wideCover.bottom + wideGap, wideTitleH);
    final wideSeek = desktop(wideTitle.bottom + wideGap, wideSeekH);
    final wideTransport = desktop(wideSeek.bottom + wideGap, wideButtonH);
    final volume = desktop(wideTransport.bottom + volumeH - 42, 40);
    final wideQuality = Rect.fromLTWH(
      volume.right - qWidth,
      volume.top,
      qWidth,
      40,
    );
    final rightW = math.max(1.0, w - left);
    final tablet = _smooth(w, 715, 1024) * _smooth(h, 470, 610);
    final lower = 1 - _smooth(rightW, 306, 356);
    final acrossTop = 1 - _smooth(rightW, 244, 306);
    final end = w - lerpDouble(116, 16, acrossTop)!;
    final topTabW = math.min(
      274.0 + tablet * 92,
      math.max(160.0, end - left - 10),
    );
    final rightTabs = Rect.fromLTWH(
      lerpDouble(end - topTabW, left + (end - left - topTabW) * .5, tablet)!,
      8 + 54 * lower,
      topTabW,
      46 + 4 * tablet,
    );

    // Portrait tablets use a horizontal cover/transport header. The
    // remaining full-width reading area is shared by lyrics and the queue.
    // Keep all controls in their original slots as the aspect ratio changes.
    final stacked = w < 564 || h < 660
        ? 0.0
        : (tabletProgress ?? (isPortraitTablet(size) ? 1.0 : 0.0)).clamp(
            0.0,
            1.0,
          );
    final band = math.min(960.0, w * .90);
    final bandX = (w - band) / 2;
    final record = math.min(band * .43, h * .34);
    final bandHeight = math.max(record, footer);
    final bandY = 64 + 10 * _smooth(h, 810, 1000);
    final bandGap = (w * .046).clamp(22.0, 52.0);
    final deckCover = Rect.fromLTWH(
      bandX,
      bandY + (bandHeight - record) * .5,
      record,
      record,
    );
    Rect controls(double y, double height) =>
        Rect.fromLTRB(deckCover.right + bandGap, y, bandX + band, y + height);
    final deckTitle = controls(bandY + (bandHeight - footer) * .5, wideTitleH);
    final deckSeek = controls(deckTitle.bottom + wideGap, wideSeekH);
    final deckTransport = controls(deckSeek.bottom + wideGap, wideButtonH);
    final deckVolume = controls(deckTransport.bottom + volumeH - 42, 40);
    final deckQuality = Rect.fromLTWH(
      deckVolume.right - qWidth,
      deckVolume.top,
      qWidth,
      40,
    );
    final deckTabs = Rect.fromCenter(
      center: Offset(w / 2, bandY + bandHeight + 54),
      width: math.min(band, 390),
      height: 52,
    );
    final deckTop = deckTabs.bottom + 10;
    final paneBottom = h - 16 - errorH - 8 * errorShare;
    final deckPane = Rect.fromLTWH(
      bandX - 16,
      deckTop,
      band + 32,
      math.max(1, paneBottom - deckTop),
    );
    final deckError = Rect.fromLTWH(bandX, h - 16 - errorH, band, errorH);

    // A direct diagonal interpolation puts the controls through both the
    // cover and the lyrics. First make room below the cover, move the
    // controls across that space, then raise them alongside the artwork.
    final makeRoom = _smooth(stacked, 0, .34);
    final across = _smooth(stacked, .34, .66);
    final rise = _smooth(stacked, .66, 1);
    final transferSide = math.max(
      78.0,
      math.min(math.min(left - 52, h * .27), h - 275 - footer - errorH),
    );
    final transferCover = Rect.fromLTWH(
      math.min(center - transferSide / 2, deckTitle.left - transferSide - 14),
      64,
      transferSide,
      transferSide,
    );
    final rowY = transferCover.bottom + 14;
    final rowShift = rowY - wideTitle.top;
    final transferTabs = rightTabs.translate(
      0,
      rowY + footer + 10 - rightTabs.top,
    );
    final transferPane = Rect.fromLTRB(
      left,
      transferTabs.bottom + 6,
      w,
      paneBottom,
    );
    Rect through(Rect a, Rect mid, Rect b) =>
        Rect.lerp(Rect.lerp(a, mid, makeRoom), b, rise)!;
    Rect adjust(Rect a, Rect b) {
      final x = Rect.lerp(a, b, across)!;
      final y = through(a, a.translate(0, rowShift), b);
      return Rect.fromLTRB(x.left, y.top, x.right, y.bottom);
    }

    Rect slot(Rect compact, Rect tablet) => Rect.lerp(compact, tablet, split)!;
    final volumeSlot = adjust(volume, deckVolume);
    final wideError = Rect.fromLTWH(
      left + 16,
      h - 16 - errorH,
      math.max(1, rightW - 32),
      errorH,
    );
    return PlayerLayout._(
      art: slot(cover, through(wideCover, transferCover, deckCover)),
      caption: slot(caption, adjust(wideTitle, deckTitle)),
      pane: slot(
        phonePane,
        through(
          Rect.fromLTRB(
            left,
            math.max(top, rightTabs.bottom + 6),
            w,
            paneBottom,
          ),
          transferPane,
          deckPane,
        ),
      ),
      seek: slot(phone(seekY, seekH), adjust(wideSeek, deckSeek)),
      transport: slot(
        phone(buttonY, buttonH),
        adjust(wideTransport, deckTransport),
      ),
      error: slot(
        phone(seekY - errorH, errorH),
        Rect.lerp(wideError, deckError, rise)!,
      ),
      quality: slot(phoneQuality, adjust(wideQuality, deckQuality)),
      volume: Rect.fromLTWH(
        volumeSlot.left,
        volumeSlot.top,
        math.max(1, volumeSlot.width - qWidth - 10),
        volumeSlot.height,
      ),
      bottomTabs: tabs,
      topTabs: through(rightTabs, transferTabs, deckTabs),
      stacked: stacked * split,
      compact: panel * (1 - split),
      paneOpacity: lerpDouble(_smooth(panel, .63, .99), 1, split)!,
      transportScale: lerpDouble(scale, wideScale, split)!,
      volumeOpacity: split,
    );
  }

  static double _artWidth(
    double left,
    double room,
    double contentWidth,
    double height,
  ) {
    // At the top of a short split screen leave room for the collapse button.
    final availableHeadroom = room - math.min(contentWidth, height * .44);
    return math.min(
      contentWidth,
      left - 120 * (1 - _smooth(availableHeadroom, 70, 114)),
    );
  }

  static double _smooth(double value, double a, double b) {
    final t = ((value - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}

/// The dock has a title/transport row and a separate timeline. All bounds
/// are in the same (safe-area local) coordinates as the expanded player.
class DockLayout {
  DockLayout(this.bounds);
  final Rect bounds;
  static double heightFor(double scale) => 80 + math.max(0.0, scale - 1) * 26;

  double get rowHeight => bounds.height - 36;
  double get centerY => bounds.top + FlowGeometry.dockInset + rowHeight * .5;
  // Both edges are inset by the same distance. The turn of the artwork
  // follows the outer superellipse, including when larger labels add height.
  double get coverInset => FlowGeometry.dockInset + (rowHeight - side) * .5;
  double get coverRadius =>
      (FlowRadius.player - coverInset).clamp(0.0, side * .5);
  double get side => math.min(FlowGeometry.thumb, rowHeight);
  double get keySize => (bounds.width * .128).clamp(34, 42);
  double get leading => bounds.left + coverInset;
  Rect get cover => Rect.fromCenter(
    center: Offset(leading + side / 2, centerY),
    width: side,
    height: side,
  );
  Rect get progress => Rect.fromLTRB(
    bounds.left + 16,
    bounds.bottom - 29,
    bounds.right - 16,
    bounds.bottom - 2,
  );
  double get wideShare => PlayerLayout._smooth(bounds.width, 408, 492);
  Rect get caption => Rect.fromLTWH(
    cover.right + FlowGeometry.gap,
    centerY - rowHeight * .5,
    math.max(1, button(1).left - cover.right - 18 - 126 * wideShare),
    rowHeight,
  );

  Rect button(int index) {
    final center = bounds.right - coverInset - keySize * 1.5 - 1;
    final side = index == 2 ? keySize + 2 : keySize;
    final x = center + (index - 2) * (keySize + 1);
    return Rect.fromCenter(
      center: Offset(x, centerY),
      width: side,
      height: side,
    );
  }
}

/// Positions, rather than routes, describe the flight. Each part has a single
/// path parameterized by the fraction revealed. Reversing the gesture visits
/// exactly the same pixels, including while a lyric transition is in flight.
class PlayerFlight {
  PlayerFlight(this.layout, Rect dock, this.progress) : mini = DockLayout(dock);
  final PlayerLayout layout;
  final DockLayout mini;
  final double progress;

  double during(double a, double b) => PlayerLayout._smooth(progress, a, b);
  // Lift sooner on a shallow player, leaving room above the previous
  // button for the duration and rail to move across its path.
  double get lift {
    final clear = PlayerLayout._smooth(layout.transport.bottom, 326, 448);
    return 1 - math.pow(1 - progress, 1.52 - clear * .13).toDouble();
  }

  // The glass opens slightly ahead of the sleeve. Its edges settle at
  // different times but always use the exact same path in reverse.
  Rect surface(Rect origin, Size viewport) {
    final t = 1 - progress;
    final sides = t * t;
    return Rect.fromLTRB(
      origin.left * sides,
      origin.top * math.pow(t, 1.67),
      viewport.width - (viewport.width - origin.right) * sides,
      viewport.height - (viewport.height - origin.bottom) * sides,
    );
  }

  double get surfaceRadius => FlowRadius.player * (1 - during(.05, 1));
  double get coverRadius => lerpDouble(
    mini.coverRadius,
    lerpDouble(FlowRadius.card, FlowRadius.thumbnail, layout.compact),
    during(.035, .82),
  )!;

  double get artworkBlend => during(.12, .81);

  double get captionCompact => 1 - during(.27, .84) * (1 - layout.compact);

  late final Rect cover = _sleeve();
  Rect _sleeve() {
    final origin = mini.cover;
    final center = Offset(
      lerpDouble(origin.center.dx, layout.art.center.dx, during(0, 1))!,
      lerpDouble(origin.center.dy, layout.art.center.dy, lift)!,
    );
    final side = lerpDouble(
      origin.width,
      layout.art.width,
      progress * (.46 + .54 * progress),
    )!;
    return Rect.fromCenter(center: center, width: side, height: side);
  }

  late final Rect title = _caption();
  Rect _caption() {
    final from = mini.caption, to = layout.caption;
    // Give the sleeve enough vertical clearance before the byline arcs
    // underneath. That keeps its right edge clear of Play on short screens.
    final clear = during(.145, .396);
    final travel = during(.389, .775);
    final height = lerpDouble(from.height, to.height, during(.26, .82))!;
    final left = lerpDouble(cover.right + FlowGeometry.gap, to.left, travel)!;
    final right = lerpDouble(from.right, to.right, during(.03, .44))!;
    final beside = cover.center.dy - height * .5;
    final below =
        cover.bottom +
        lerpDouble(
          6,
          math.max(3.0, to.top - layout.art.bottom),
          during(.55, 1),
        )!;
    final byArtwork = PlayerLayout._smooth(layout.compact, .72, 1);
    final approach = lerpDouble(beside, below, clear * (1 - byArtwork))!;
    final top = lerpDouble(
      lerpDouble(approach, to.top, during(.90, 1)),
      lerpDouble(beside, to.top, during(.32, .96)),
      layout.stacked,
    )!;
    return Rect.fromLTWH(left, top, math.max(1, right - left), height);
  }

  Rect button(int index) {
    final bounds = layout.transport;
    final scale = math.min(layout.transportScale, bounds.width / 250);
    final full = const [42.0, 48.0, 66.0, 48.0, 42.0][index] * scale;
    final gap = (bounds.width - scale * 246) / 6;
    final x =
        bounds.left +
        gap * (index + 1) +
        const [21, 66, 123, 180, 225][index] * scale;
    final from = mini.button(index);
    final to = Rect.fromCenter(
      center: Offset(x, bounds.center.dy),
      width: full,
      height: full,
    );
    final travel = during(.40, 1);
    final slot = Rect.lerp(from, to, travel)!;
    final drop = math.max(0.0, to.center.dy - from.center.dy);
    return slot.translate(0, drop * (during(.17, .52) - travel));
  }

  double get _lowerTools =>
      layout.volumeOpacity *
      math.max(0, button(2).bottom + 3 - layout.quality.top);
  Rect get quality => layout.quality.translate(0, _lowerTools);
  Rect get volume => layout.volume.translate(0, _lowerTools);

  double get _lowerPane =>
      layout.stacked * math.max(0, volume.bottom + 8 - layout.topTabs.top);
  Rect get topTabs => layout.topTabs.translate(0, _lowerPane);
  Rect get pane => layout.pane.translate(0, _lowerPane);

  /// The playhead never fades out. It shortens while passing to the left of
  /// the transport buttons and expands once above them. Its value is always
  /// independent of geometry and follows the playback clock.
  Rect get seek {
    final from = mini.progress, to = layout.seek;
    final pass = mini.button(1).left - 9;
    final right = lerpDouble(
      lerpDouble(from.right, pass, during(0, .24)),
      to.right,
      during(.47, .91),
    )!;
    final x = lerpDouble(from.left, to.left, during(.41, .94))!;
    final left = lerpDouble(
      x,
      math.max(x, cover.right + 7),
      layout.stacked * during(.18, .37),
    )!;
    final y = lerpDouble(
      lerpDouble(from.center.dy, mini.centerY - 45, during(.22, .49)),
      to.center.dy,
      during(.47, .98),
    )!;
    final h = lerpDouble(from.height, to.height, during(.43, .96))!;
    // A phone can rotate while the bottom dock is still retiring. Keep the
    // rail below the moving byline, even in that intermediate viewport.
    final floor = title.bottom + 10 + (h * .5 - 13) * during(.39, 1);
    // On portrait tablets the rail and buttons travel nearly a full
    // viewport. Lead the buttons only after clearing them horizontally.
    final lead = lerpDouble(from.center.dy, to.center.dy, during(.235, .90))!;
    final centerY = math.max(lerpDouble(y, lead, layout.stacked)!, floor);
    return Rect.fromLTRB(
      left,
      centerY - h * .5,
      math.max(left + 1, right),
      centerY + h * .5,
    );
  }
}
