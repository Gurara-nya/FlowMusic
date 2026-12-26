import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/settings/app_settings.dart';

const appLocale = Locale('zh', 'CN');

/// Memoized ThemeData instances so PrismApp's ThemeCrossFade only animates
/// when the HCT seed, style, or pureBlack preference actually changes.
final _themes = <Brightness, ({Object inputs, ThemeData theme})>{};
final _schemes = <(int, Brightness, ColorStyle, bool), ColorScheme>{};

ColorScheme flowColorSchemeFor(
  int seed,
  Brightness brightness,
  ColorStyle style, {
  bool pureBlack = false,
}) => _schemes.putIfAbsent(
  (seed, brightness, style, pureBlack),
  () => seededColorScheme(
    seedColor: Color(seed),
    brightness: brightness,
    style: style,
  ).toPureBlack(pureBlack),
);

ThemeData watchFlowTheme(WidgetRef ref, Brightness brightness) {
  final (seed, style, pureBlack) = ref.watch(
    appSettingsProvider.select(
      (s) => (s.effectiveSeedColor, s.colorStyle, s.pureBlack),
    ),
  );
  final inputs = (defaultTargetPlatform, seed, style, pureBlack);
  if (_themes[brightness] case (inputs: final known, :final theme)
      when known == inputs) {
    return theme;
  }
  final theme = ThemeData(
    colorScheme: flowColorSchemeFor(
      seed,
      brightness,
      style,
      pureBlack: pureBlack,
    ),
    fontFamilyFallback: appFontFamilyFallback(
      platform: defaultTargetPlatform,
      locales: const [appLocale],
    ),
  );
  _themes[brightness] = (inputs: inputs, theme: theme);
  return theme;
}
