import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import '../providers/netease_client.dart';

@immutable
class AppSettingsState {
  const AppSettingsState({
    this.themeMode = ThemeMode.dark,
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
  final AudioQualityLevel preferredQuality;
  final String customApiBaseUrl;
  final String neteaseCookie;
  final NeteaseAccountProfile? accountProfile;
  final bool preferAmllTtml;
  final bool showTranslation;
  final bool showRomanization;
  final bool autoLandscapeCoverFlow;

  bool get isLoggedIn => accountProfile != null && neteaseCookie.isNotEmpty;

  AppSettingsState copyWith({
    ThemeMode? themeMode,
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
    final val = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    };
    await _prefs.setString(_kThemeMode, val);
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
