import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'app_glyphs.dart';
import 'music_glyphs.dart';

/// The badge color of a settings row's glyph, by what the row is about.
final _glyphTones = <Glyph, GlyphTone>{
  MusicGlyphs.musicNote: GlyphTone.connection,
  MusicGlyphs.album: GlyphTone.connection,
  MusicGlyphs.qrCode: GlyphTone.connection,
  MusicGlyphs.user: GlyphTone.connection,
  MusicGlyphs.lyrics: GlyphTone.data,
  MusicGlyphs.coverFlow: GlyphTone.data,
  AppGlyphs.resources: GlyphTone.data,
  AppGlyphs.paintbrush: GlyphTone.settings,
  AppGlyphs.liquidGlass: GlyphTone.settings,
  AppGlyphs.pureBlack: GlyphTone.settings,
  AppGlyphs.sliders: GlyphTone.settings,
  AppGlyphs.settings: GlyphTone.settings,
  AppGlyphs.info: GlyphTone.system,
  AppGlyphs.clock: GlyphTone.system,
};

GlyphTone glyphToneOf(Glyph glyph) =>
    _glyphTones[glyph] ?? GlyphTone.connection;
