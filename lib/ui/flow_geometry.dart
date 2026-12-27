/// Shared logical pixels for a phone, a split view and a tablet. The
/// viewport supplies the safe area separately, so left and right remain
/// symmetric inside the window the app can actually use.
abstract final class FlowGeometry {
  static const double edge = 16;
  static const double wideEdge = 20;
  static const double gap = 12;
  static const double columnGap = 16;
  static const double rowInset = 6;
  static const double thumb = 44;
  static const double dockInset = 10;
  static const double playerWidth = 440;
  static const double maxDock = 680;

  static double margin(double width) =>
      edge + (wideEdge - edge) * ((width - 600) / 160).clamp(0.0, 1.0);
}

/// Radius follows the role of a surface. A press, shadow, clip and return
/// mask for the same object always use the same value.
abstract final class FlowRadius {
  static const double thumbnail = 10;
  static const double row = thumbnail + FlowGeometry.rowInset;
  static const double album = 20;
  static const double card = 24;
  static const double player = 28;
}
