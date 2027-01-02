import 'package:prism_ui/icons/icons.dart';

/// Vector glyphs drawn on prism_ui's 24x24 optical grid so NavigationDock's
/// lifted refractive magnifier lens and Sidebar render subpixel-sharp strokes.
abstract final class MusicGlyphs {
  /// Home discovery wave / house.
  static const home = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 10.6, 1.4),
      GlyphVertex(12, 3.8, 1.6),
      GlyphVertex(20, 10.6, 1.4),
      GlyphVertex(20, 19.4, 2.0),
      GlyphVertex(4, 19.4, 2.0),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(9.4, 19.2),
      GlyphVertex(9.4, 14.2, 1.2),
      GlyphVertex(14.6, 14.2, 1.2),
      GlyphVertex(14.6, 19.2),
    ], role: GlyphRole.detail),
  ]);

  /// Explore compass.
  static const explore = Glyph([
    GlyphCircle(12, 12, 8.8),
    GlyphPolyline(
      [
        GlyphVertex(15.8, 8.2, 0.5),
        GlyphVertex(13.6, 13.6, 0.6),
        GlyphVertex(8.2, 15.8, 0.5),
        GlyphVertex(10.4, 10.4, 0.6),
      ],
      closed: true,
      role: GlyphRole.detail,
    ),
  ]);

  /// Music library stacked records/albums.
  static const library = Glyph([
    GlyphBox(3.2, 4.2, 7.8, 19.8, 1.8),
    GlyphBox(8.4, 4.2, 13.0, 19.8, 1.8),
    GlyphPolyline([
      GlyphVertex(14.4, 5.8, 1.5),
      GlyphVertex(18.6, 4.7, 1.5),
      GlyphVertex(21.6, 18.7, 1.5),
      GlyphVertex(17.4, 19.8, 1.5),
    ], closed: true),
  ]);

  /// Beamed eighth notes.
  static const musicNote = Glyph([
    GlyphCircle(7.4, 17.4, 2.5),
    GlyphCircle(16.8, 15.8, 2.5),
    GlyphPolyline([
      GlyphVertex(9.8, 17.2),
      GlyphVertex(9.8, 6.6, 1.0),
      GlyphVertex(19.2, 5.0, 1.0),
      GlyphVertex(19.2, 15.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.8, 9.8),
      GlyphVertex(19.2, 8.2),
    ], role: GlyphRole.detail),
  ]);

  /// Rounded play triangle.
  static const play = Glyph([
    GlyphPath(
      'M7.4 5.4C7.4 4.3 8.6 3.7 9.5 4.3L18.8 10.7C19.6 11.3 19.6 12.7 '
      '18.8 13.3L9.5 19.7C8.6 20.3 7.4 19.7 7.4 18.6Z',
      solid: true,
    ),
  ]);

  /// Rounded pause bars.
  static const pause = Glyph([
    GlyphPath(
      'M7.2 5C6.4 5 5.8 5.6 5.8 6.4V17.6C5.8 18.4 6.4 19 7.2 19H9.2'
      'C10 19 10.6 18.4 10.6 17.6V6.4C10.6 5.6 10 5 9.2 5Z',
      solid: true,
    ),
    GlyphPath(
      'M14.8 5C14 5 13.4 5.6 13.4 6.4V17.6C13.4 18.4 14 19 14.8 19H16.8'
      'C17.6 19 18.2 18.4 18.2 17.6V6.4C18.2 5.6 17.6 5 16.8 5Z',
      solid: true,
    ),
  ]);

  /// Skip next.
  static const skipNext = Glyph([
    GlyphPath(
      'M5.6 6.2C5.6 5.2 6.7 4.6 7.5 5.2L15.2 10.9C15.9 11.4 15.9 12.6 '
      '15.2 13.1L7.5 18.8C6.7 19.4 5.6 18.8 5.6 17.8Z',
      solid: true,
    ),
    GlyphPolyline([
      GlyphVertex(18.2, 5.6),
      GlyphVertex(18.2, 18.4),
    ], role: GlyphRole.line),
  ]);

  /// Skip previous.
  static const skipPrevious = Glyph([
    GlyphPath(
      'M18.4 6.2C18.4 5.2 17.3 4.6 16.5 5.2L8.8 10.9C8.1 11.4 8.1 12.6 '
      '8.8 13.1L16.5 18.8C17.3 19.4 18.4 18.8 18.4 17.8Z',
      solid: true,
    ),
    GlyphPolyline([
      GlyphVertex(5.8, 5.6),
      GlyphVertex(5.8, 18.4),
    ], role: GlyphRole.line),
  ]);

  /// Outline heart.
  static const heart = Glyph([
    GlyphPath(
      'M12 19.8C12 19.8 4 14.5 4 8.9C4 6.2 6.1 4.2 8.7 4.2C10.3 4.2 '
      '11.4 5 12 6.1C12.6 5 13.7 4.2 15.3 4.2C17.9 4.2 20 6.2 20 8.9'
      'C20 14.5 12 19.8 12 19.8Z',
    ),
  ]);

  /// Solid filled heart.
  static const heartSolid = Glyph([
    GlyphPath(
      'M12 20.2C12 20.2 3.6 14.7 3.6 8.8C3.6 5.9 5.8 3.8 8.6 3.8C10.3 3.8 '
      '11.4 4.7 12 5.9C12.6 4.7 13.7 3.8 15.4 3.8C18.2 3.8 20.4 5.9 20.4 8.8'
      'C20.4 14.7 12 20.2 12 20.2Z',
      solid: true,
    ),
  ]);

  /// Synchronized lyrics quote / lines.
  static const lyrics = Glyph([
    GlyphBox(3.5, 4.0, 20.5, 20.0, 4.5),
    GlyphPolyline([
      GlyphVertex(7.5, 8.8),
      GlyphVertex(16.5, 8.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.5, 12.4),
      GlyphVertex(14.5, 12.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(7.5, 16.0),
      GlyphVertex(11.8, 16.0),
    ], role: GlyphRole.detail),
  ]);

  /// Comments speech bubble.
  static const comments = Glyph([
    GlyphPath(
      'M4 11.5C4 7.1 7.6 3.8 12 3.8C16.4 3.8 20 7.1 20 11.5C20 15.9 '
      '16.4 19.2 12 19.2C10.6 19.2 9.3 18.9 8.1 18.3L4.4 19.8L5.4 16.3'
      'C4.5 14.9 4 13.3 4 11.5Z',
    ),
    GlyphCircle(9.0, 11.5, 0.9, solid: true, role: GlyphRole.detail),
    GlyphCircle(12.0, 11.5, 0.9, solid: true, role: GlyphRole.detail),
    GlyphCircle(15.0, 11.5, 0.9, solid: true, role: GlyphRole.detail),
  ]);

  /// Up-next playback queue.
  static const queue = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 7.0),
      GlyphVertex(19.5, 7.0),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.5, 12.0),
      GlyphVertex(19.5, 12.0),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.5, 17.0),
      GlyphVertex(13.5, 17.0),
    ], role: GlyphRole.detail),
    GlyphPath(
      'M16.2 14.8L19.8 17.0L16.2 19.2Z',
      solid: true,
      role: GlyphRole.detail,
    ),
  ]);

  /// Repeat loop.
  static const repeat = Glyph([
    GlyphPolyline([
      GlyphVertex(17, 4.5),
      GlyphVertex(19.8, 7.2, 0.4),
      GlyphVertex(17, 10.0),
    ], role: GlyphRole.line),
    GlyphPath(
      'M4.5 11.2V9.2C4.5 8.1 5.4 7.2 6.5 7.2H19.4',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(7, 19.5),
      GlyphVertex(4.2, 16.8, 0.4),
      GlyphVertex(7, 14.0),
    ], role: GlyphRole.line),
    GlyphPath(
      'M19.5 12.8V14.8C19.5 15.9 18.6 16.8 17.5 16.8H4.6',
      role: GlyphRole.line,
    ),
  ]);

  /// Repeat single track.
  static const repeatOne = Glyph([
    GlyphPolyline([
      GlyphVertex(17, 4.5),
      GlyphVertex(19.8, 7.2, 0.4),
      GlyphVertex(17, 10.0),
    ], role: GlyphRole.line),
    GlyphPath(
      'M4.5 11.2V9.2C4.5 8.1 5.4 7.2 6.5 7.2H19.4',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M19.5 12.8V14.8C19.5 15.9 18.6 16.8 17.5 16.8H4.6',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(11.2, 10.6),
      GlyphVertex(12.4, 9.8, 0.2),
      GlyphVertex(12.4, 14.4),
    ], role: GlyphRole.detail),
  ]);

  /// Sequential play (play in order and stop at end).
  static const sequential = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 7.2),
      GlyphVertex(19.2, 7.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(16.6, 4.6),
      GlyphVertex(19.4, 7.2, 0.3),
      GlyphVertex(16.6, 9.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.5, 12.2),
      GlyphVertex(15.5, 12.2),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(4.5, 17.2),
      GlyphVertex(19.2, 17.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(16.6, 14.6),
      GlyphVertex(19.4, 17.2, 0.3),
      GlyphVertex(16.6, 19.8),
    ], role: GlyphRole.line),
  ]);

  /// Shuffle crossing arrows.
  static const shuffle = Glyph([
    GlyphPolyline([
      GlyphVertex(4.2, 7.4),
      GlyphVertex(8.6, 7.4, 1.8),
      GlyphVertex(15.4, 16.6, 1.8),
      GlyphVertex(19.6, 16.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.2, 16.6),
      GlyphVertex(8.6, 16.6, 1.8),
      GlyphVertex(15.4, 7.4, 1.8),
      GlyphVertex(19.6, 7.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(17.4, 5.2),
      GlyphVertex(19.8, 7.4, 0.4),
      GlyphVertex(17.4, 9.6),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(17.4, 14.4),
      GlyphVertex(19.8, 16.6, 0.4),
      GlyphVertex(17.4, 18.8),
    ], role: GlyphRole.line),
  ]);

  /// Speaker volume.
  static const volume = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 9.6, 0.8),
      GlyphVertex(8.2, 9.6, 0.6),
      GlyphVertex(12.6, 5.8, 0.8),
      GlyphVertex(12.6, 18.2, 0.8),
      GlyphVertex(8.2, 14.4, 0.6),
      GlyphVertex(4.5, 14.4, 0.8),
    ], closed: true),
    GlyphPath(
      'M15.8 9.0C17.1 10.4 17.1 13.6 15.8 15.0',
      role: GlyphRole.detail,
    ),
    GlyphPath('M18.4 6.8C20.5 9.6 20.5 14.4 18.4 17.2', role: GlyphRole.detail),
  ]);

  /// Album vinyl disc.
  static const album = Glyph([
    GlyphCircle(12, 12, 8.8),
    GlyphCircle(12, 12, 2.6, role: GlyphRole.detail),
  ]);

  /// QR scan login.
  static const qrCode = Glyph([
    GlyphBox(4, 4, 10.5, 10.5, 1.6),
    GlyphBox(13.5, 4, 20, 10.5, 1.6),
    GlyphBox(4, 13.5, 10.5, 20, 1.6),
    GlyphBox(13.8, 13.8, 19.6, 19.6, 1.4, role: GlyphRole.detail),
  ]);

  /// User profile.
  static const user = Glyph([
    GlyphCircle(12, 8.2, 3.6),
    GlyphPath(
      'M5.2 19.4C5.9 15.9 8.6 14.2 12 14.2C15.4 14.2 18.1 15.9 18.8 19.4',
      role: GlyphRole.detail,
    ),
  ]);

  /// Headphones for audiobook / spoken-audio hub.
  static const headphones = Glyph([
    GlyphPath(
      'M4.5 13.4V11.8C4.5 7.5 7.8 4.2 12 4.2C16.2 4.2 19.5 7.5 19.5 11.8V13.4',
      role: GlyphRole.line,
    ),
    GlyphBox(3.4, 12.2, 7.2, 18.8, 1.8),
    GlyphBox(16.8, 12.2, 20.6, 18.8, 1.8),
  ]);
}
