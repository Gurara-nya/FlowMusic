import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../providers/netease_client.dart';

/// Optical appearance of floating surfaces (matches PaperBase's `GlassLook`).
enum GlassLook {
  clear('通透折射', '背景折射、边缘红蓝色散与内发光'),
  frosted('磨砂雾化', '柔和散射背景色彩，文字更沉静'),
  opaque('实色面板', '关闭折射与模糊，极低功耗');

  const GlassLook(this.label, this.detail);
  final String label;
  final String detail;

  static GlassLook fromName(String? raw) {
    for (final g in GlassLook.values) {
      if (g.name == raw) return g;
    }
    return GlassLook.clear;
  }
}

const List<int> flowSeedColors = [
  0xFFEC4949, // NetEase Warm Crimson
  0xFF007AFF, // Ocean Sapphire
  0xFFAF52DE, // Amethyst Violet
  0xFFFF9500, // Sunset Amber
  0xFF34C759, // Emerald Mint
  0xFFFF2D55, // Rose Quartz
  0xFF5856D6, // Indigo Glow
  0xFF00C7BE, // Cyan Lagoon
];

@immutable
class AppSettingsState {
  const AppSettingsState({
    this.themeMode = ThemeMode.dark,
    this.pureBlack = false,
    this.seedColor = 0xFFEC4949,
    this.colorStyle = ColorStyle.vivid,
    this.dynamicCoverTheme = true,
    this.activeCoverSeed,
    this.glassLook = GlassLook.clear,
    this.textScale,
    this.sidebarExpanded = true,
    this.preferredQuality = AudioQualityLevel.exhigh,
    this.customApiBaseUrl = '',
    this.neteaseCookie = '',
    this.accountProfile,
    this.preferAmllTtml = true,
    this.showTranslation = true,
    this.showRomanization = true,
    this.autoLandscapeCoverFlow = true,
  });

  final ThemeMode themeMode;
  final bool pureBlack;
  final int seedColor;
  final ColorStyle colorStyle;
  final bool dynamicCoverTheme;
  final int? activeCoverSeed;
  final GlassLook glassLook;
  final double? textScale;
  final bool sidebarExpanded;

  final AudioQualityLevel preferredQuality;
  final String customApiBaseUrl;
  final String neteaseCookie;
  final NeteaseAccountProfile? accountProfile;
  final bool preferAmllTtml;
  final bool showTranslation;
  final bool showRomanization;
  final bool autoLandscapeCoverFlow;

  bool get isLoggedIn => accountProfile != null && neteaseCookie.isNotEmpty;

  int get effectiveSeedColor =>
      (dynamicCoverTheme && activeCoverSeed != null)
          ? activeCoverSeed!
          : seedColor;

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    bool? pureBlack,
    int? seedColor,
    ColorStyle? colorStyle,
    bool? dynamicCoverTheme,
    int? activeCoverSeed,
    bool clearActiveCoverSeed = false,
    GlassLook? glassLook,
    double? textScale,
    bool clearTextScale = false,
    bool? sidebarExpanded,
    AudioQualityLevel? preferredQuality,
    String? customApiBaseUrl,
    String? neteaseCookie,
    NeteaseAccountProfile? accountProfile,
    bool clearAccount = false,
    bool? preferAmllTtml,
    bool? showTranslation,
    bool? showRomanization,
    bool? autoLandscapeCoverFlow,
  }) {
    return AppSettingsState(
      themeMode: themeMode ?? this.themeMode,
      pureBlack: pureBlack ?? this.pureBlack,
      seedColor: seedColor ?? this.seedColor,
      colorStyle: colorStyle ?? this.colorStyle,
      dynamicCoverTheme: dynamicCoverTheme ?? this.dynamicCoverTheme,
      activeCoverSeed: clearActiveCoverSeed
          ? null
          : (activeCoverSeed ?? this.activeCoverSeed),
      glassLook: glassLook ?? this.glassLook,
      textScale: clearTextScale ? null : (textScale ?? this.textScale),
      sidebarExpanded: sidebarExpanded ?? this.sidebarExpanded,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      customApiBaseUrl: customApiBaseUrl ?? this.customApiBaseUrl,
      neteaseCookie:
          clearAccount ? '' : (neteaseCookie ?? this.neteaseCookie),
      accountProfile:
          clearAccount ? null : (accountProfile ?? this.accountProfile),
      preferAmllTtml: preferAmllTtml ?? this.preferAmllTtml,
      showTranslation: showTranslation ?? this.showTranslation,
      showRomanization: showRomanization ?? this.showRomanization,
      autoLandscapeCoverFlow:
          autoLandscapeCoverFlow ?? this.autoLandscapeCoverFlow,
    );
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

final neteaseClientProvider = Provider<NeteaseClient>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return NeteaseClient(
    initialCookie: prefs.getString('flow_netease_cookie') ?? '',
    customApiBaseUrl: prefs.getString('flow_custom_api_url') ?? '',
  );
});

final appSettingsProvider =
    NotifierProvider<AppSettingsNotifier, AppSettingsState>(
      AppSettingsNotifier.new,
    );

class AppSettingsNotifier extends Notifier<AppSettingsState> {
  static const _kThemeMode = 'flow_theme_mode';
  static const _kPureBlack = 'flow_pure_black';
  static const _kSeedColor = 'flow_seed_color';
  static const _kColorStyle = 'flow_color_style';
  static const _kDynamicCover = 'flow_dynamic_cover_theme';
  static const _kGlassLook = 'flow_glass_look';
  static const _kTextScale = 'flow_text_scale';
  static const _kSidebarExpanded = 'flow_sidebar_expanded';
  static const _kQuality = 'flow_preferred_quality';
  static const _kCustomApi = 'flow_custom_api_url';
  static const _kCookie = 'flow_netease_cookie';
  static const _kProfile = 'flow_netease_profile';
  static const _kAmll = 'flow_prefer_amll';
  static const _kTrans = 'flow_show_translation';
  static const _kRoma = 'flow_show_romanization';
  static const _kAutoCoverFlow = 'flow_auto_cover_flow';

  @override
  AppSettingsState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final themeStr = prefs.getString(_kThemeMode) ?? 'dark';
    final themeMode = switch (themeStr) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };

    final styleStr = prefs.getString(_kColorStyle) ?? 'vivid';
    final colorStyle = ColorStyle.values.firstWhere(
      (s) => s.name == styleStr,
      orElse: () => ColorStyle.vivid,
    );

    NeteaseAccountProfile? profile;
    final rawProfile = prefs.getString(_kProfile);
    if (rawProfile != null && rawProfile.isNotEmpty) {
      try {
        profile = NeteaseAccountProfile.fromJson(
          jsonDecode(rawProfile) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    return AppSettingsState(
      themeMode: themeMode,
      pureBlack: prefs.getBool(_kPureBlack) ?? false,
      seedColor: prefs.getInt(_kSeedColor) ?? 0xFFEC4949,
      colorStyle: colorStyle,
      dynamicCoverTheme: prefs.getBool(_kDynamicCover) ?? true,
      glassLook: GlassLook.fromName(prefs.getString(_kGlassLook)),
      textScale: prefs.getDouble(_kTextScale),
      sidebarExpanded: prefs.getBool(_kSidebarExpanded) ?? true,
      preferredQuality: AudioQualityLevel.fromLevel(prefs.getString(_kQuality)),
      customApiBaseUrl: prefs.getString(_kCustomApi) ?? '',
      neteaseCookie: prefs.getString(_kCookie) ?? '',
      accountProfile: profile,
      preferAmllTtml: prefs.getBool(_kAmll) ?? true,
      showTranslation: prefs.getBool(_kTrans) ?? true,
      showRomanization: prefs.getBool(_kRoma) ?? true,
      autoLandscapeCoverFlow: prefs.getBool(_kAutoCoverFlow) ?? true,
    );
  }

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);
  NeteaseClient get _client => ref.read(neteaseClientProvider);

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await _prefs.setString(_kThemeMode, mode.name);
  }

  Future<void> setPureBlack(bool enabled) async {
    state = state.copyWith(pureBlack: enabled);
    await _prefs.setBool(_kPureBlack, enabled);
  }

  Future<void> setSeedColor(int colorValue) async {
    state = state.copyWith(seedColor: colorValue);
    await _prefs.setInt(_kSeedColor, colorValue);
  }

  Future<void> setColorStyle(ColorStyle style) async {
    state = state.copyWith(colorStyle: style);
    await _prefs.setString(_kColorStyle, style.name);
  }

  Future<void> setDynamicCoverTheme(bool enabled) async {
    state = state.copyWith(dynamicCoverTheme: enabled);
    await _prefs.setBool(_kDynamicCover, enabled);
  }

  void updateActiveCoverSeed(int? argb) {
    if (state.activeCoverSeed == argb) return;
    if (argb == null) {
      state = state.copyWith(clearActiveCoverSeed: true);
    } else {
      state = state.copyWith(activeCoverSeed: argb);
    }
  }

  Future<void> setGlassLook(GlassLook look) async {
    state = state.copyWith(glassLook: look);
    await _prefs.setString(_kGlassLook, look.name);
  }

  Future<void> setTextScale(double? scale) async {
    if (scale == null) {
      state = state.copyWith(clearTextScale: true);
      await _prefs.remove(_kTextScale);
    } else {
      state = state.copyWith(textScale: scale);
      await _prefs.setDouble(_kTextScale, scale);
    }
  }

  Future<void> toggleSidebarExpanded() async {
    final next = !state.sidebarExpanded;
    state = state.copyWith(sidebarExpanded: next);
    await _prefs.setBool(_kSidebarExpanded, next);
  }

  Future<void> setPreferredQuality(AudioQualityLevel quality) async {
    state = state.copyWith(preferredQuality: quality);
    await _prefs.setString(_kQuality, quality.level);
  }

  Future<void> setCustomApiBaseUrl(String url) async {
    final trimmed = url.trim();
    _client.updateCustomApiBaseUrl(trimmed);
    state = state.copyWith(customApiBaseUrl: _client.customApiBaseUrl);
    await _prefs.setString(_kCustomApi, _client.customApiBaseUrl);
  }

  Future<NeteaseAccountProfile?> applyCookieAndVerify(String rawCookie) async {
    _client.updateCookie(rawCookie);
    final profile = await _client.fetchCurrentAccount();
    if (profile != null) {
      state = state.copyWith(
        neteaseCookie: _client.cookieString,
        accountProfile: profile,
      );
      await _prefs.setString(_kCookie, _client.cookieString);
      await _prefs.setString(_kProfile, jsonEncode(profile.toJson()));
      return profile;
    }
    return null;
  }

  Future<void> logout() async {
    _client.updateCookie('');
    state = state.copyWith(clearAccount: true);
    await _prefs.remove(_kCookie);
    await _prefs.remove(_kProfile);
  }

  Future<void> setPreferAmllTtml(bool enabled) async {
    state = state.copyWith(preferAmllTtml: enabled);
    await _prefs.setBool(_kAmll, enabled);
  }

  Future<void> setShowTranslation(bool enabled) async {
    state = state.copyWith(showTranslation: enabled);
    await _prefs.setBool(_kTrans, enabled);
  }

  Future<void> setShowRomanization(bool enabled) async {
    state = state.copyWith(showRomanization: enabled);
    await _prefs.setBool(_kRoma, enabled);
  }

  Future<void> setAutoLandscapeCoverFlow(bool enabled) async {
    state = state.copyWith(autoLandscapeCoverFlow: enabled);
    await _prefs.setBool(_kAutoCoverFlow, enabled);
  }
}
