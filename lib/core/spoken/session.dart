import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'ximalaya_site.dart';

enum SpokenSession {
  unknown('扫码登录', '在官网验证'),
  remembered('上次已登录', '点按验证登录状态'),
  checking('正在验证', '等待喜马拉雅官网'),
  current('已登录', '查看我的订阅'),
  expired('需要重新登录', '官网会话已失效');

  const SpokenSession(this.title, this.subtitle);
  final String title, subtitle;
}

final spokenSessionProvider = NotifierProvider<SpokenAccount, SpokenSession>(
  SpokenAccount.new,
);

/// The runtime owns cookies including HttpOnly values. The only durable
/// account hint in Flutter is whether the site confirmed a subscription page.
class SpokenAccount extends Notifier<SpokenSession> {
  static const _hint = 'flow_xm_access_confirmed_v1';
  @override
  SpokenSession build() =>
      ref.watch(sharedPreferencesProvider).getBool(_hint) == true
      ? SpokenSession.remembered
      : SpokenSession.unknown;
  SpokenSession? _beforeCheck;

  void checking() {
    if (state == SpokenSession.checking) return;
    _beforeCheck = state;
    state = SpokenSession.checking;
  }

  void verified() {
    _beforeCheck = null;
    if (state == SpokenSession.current) return;
    state = SpokenSession.current;
    ref.read(sharedPreferencesProvider).setBool(_hint, true).ignore();
  }

  void redirected() {
    final before = _beforeCheck ?? state;
    _beforeCheck = null;
    state = before == SpokenSession.unknown
        ? SpokenSession.unknown
        : SpokenSession.expired;
    ref.read(sharedPreferencesProvider).remove(_hint).ignore();
  }

  void unconfirmed() {
    if (state != SpokenSession.checking) return;
    state = _beforeCheck == SpokenSession.current
        ? SpokenSession.remembered
        : (_beforeCheck ?? SpokenSession.unknown);
    _beforeCheck = null;
  }

  void endCheck() {
    // The browser can be disposed in the middle of a frame.
    scheduleMicrotask(() {
      if (ref.mounted) unconfirmed();
    });
  }

  Uri get destination =>
      state == SpokenSession.expired || state == SpokenSession.unknown
      ? XmSite.login
      : XmSite.subscriptions;
}

const _webStorage = MethodChannel('com.gurara.flowmusic/web-storage');

/// Request persistence only for cookies that the issuer allows to survive
/// process exit. WebView2 manages this automatically in its user-data folder.
Future<void> flushSiteSession() async {
  try {
    await _webStorage.invokeMethod<void>('flush');
  } on MissingPluginException {
    // The platform owns writes.
  } on PlatformException {
    // WebView will also persist normally according to its own schedule.
  }
}
