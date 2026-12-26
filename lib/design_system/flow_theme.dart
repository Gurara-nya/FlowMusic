import 'package:material_ui/material_ui.dart';

/// FlowMusic (流光音乐) design tokens, adaptive typography, motion curves,
/// and responsive layout metrics.
class FlowTheme {
  FlowTheme._();

  /// Warm NetEase-inspired crimson accent.
  static const Color accent = Color(0xFFEC4949);
  static const Color accentDeep = Color(0xFFC92929);
  static const Color accentSoft = Color(0xFFF85B5B);

  static const LinearGradient accentGradient = LinearGradient(
    colors: [accentSoft, accentDeep],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  // Dark / Light base surfaces
  static const Color darkBackground = Color(0xFF0E0E11);
  static const Color darkGroupedBackground = Color(0xFF101014);
  static const Color darkSurface = Color(0xFF1B1B20);
  static const Color darkElevated = Color(0xFF24242B);

  static const Color lightBackground = Color(0xFFF3F3F7);
  static const Color lightGroupedBackground = Color(0xFFF2F2F6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightElevated = Color(0xFFF9F9FC);

  // Radii
  static const double radiusBadge = 5;
  static const double radiusSmall = 7;
  static const double radiusStandard = 10;
  static const double radiusLarge = 14;
  static const double radiusPanel = 20;
  static const double radiusCover = 22;
  static const double radiusChrome = 28;

  // Spacing rhythm
  static const double spaceMicro = 2;
  static const double spaceTight = 4;
  static const double spaceSmall = 8;
  static const double spaceControl = 12;
  static const double spaceComponent = 16;
  static const double spacePhonePage = 18;
  static const double spacePage = 24;
  static const double spaceSection = 24;
  static const double spaceDiscovery = 30;

  // Responsive layout breakpoints
  static const double compactBreakpoint = 780;
  static const double widePlayerSplitBreakpoint = 720;
  static const double desktopSidebarWidth = 264;

  // Floating chrome metrics (Android-first + Desktop)
  static const double mobileTabBarHeight = 62;
  static const double mobileMiniPlayerHeight = 56;
  static const double mobileChromeHorizontalMargin = 14;
  static const double mobileChromeGap = 8;
  static const double mobileChromeBottomGap = 8;

  static const double landscapeBarHeight = 52;
  static const double desktopPlayerBarHeight = 68;

  static double mobileBottomClearance({required bool hasTrack}) {
    final base = mobileTabBarHeight + mobileChromeBottomGap + 20;
    if (!hasTrack) return base;
    return base + mobileMiniPlayerHeight + mobileChromeGap;
  }

  // Motion curves
  static const Duration quickDuration = Duration(milliseconds: 160);
  static const Duration standardDuration = Duration(milliseconds: 260);
  static const Duration smoothDuration = Duration(milliseconds: 380);
  static const Duration modalDuration = Duration(milliseconds: 440);

  /// Matches Coda's signature page slide & modal curve (0.32, 0.72, 0, 1).
  static const Cubic fluidCurve = Cubic(0.32, 0.72, 0.0, 1.0);
  static const Cubic snappySpringCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  static ThemeData buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? darkBackground : lightBackground;
    final surface = isDark ? darkSurface : lightSurface;
    final onSurface = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF141417);
    final secondaryText =
        isDark ? const Color(0x99EBEBF5) : const Color(0x993C3C43);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: Colors.white,
      secondary: accentSoft,
      onSecondary: Colors.white,
      error: const Color(0xFFFF453A),
      onError: Colors.white,
      surface: surface,
      onSurface: onSurface,
      onSurfaceVariant: secondaryText,
      outline: isDark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.black.withValues(alpha: 0.08),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: bg,
      colorScheme: colorScheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      dividerColor: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: Colors.white,
        inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
        thumbColor: Colors.white,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
          color: onSurface,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: onSurface,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          color: onSurface,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: secondaryText,
        ),
        labelSmall: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: secondaryText,
        ),
      ),
    );
  }
}
