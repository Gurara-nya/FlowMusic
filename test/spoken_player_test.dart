import 'dart:async';

import 'package:flowmusic/core/spoken/session.dart';
import 'package:flowmusic/core/spoken/site_reader.dart';
import 'package:flowmusic/core/spoken/transport.dart';
import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/features/spoken/transport_bar.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'flow_test_app.dart';

Map<String, dynamic> signal({
  String title = '人文故事',
  int position = 16000,
  bool playing = false,
}) => {
  'key': 'sound/315',
  'title': title,
  'duration': 245000,
  'position': position,
  'playing': playing,
  'ready': true,
  'seek': true,
  'previous': true,
  'next': true,
};

void main() {
  setUpAll(loadFonts);
  test(
    'after restart recheck the website, only a hint resides in settings',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer create() => ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      var root = create();
      var account = root.read(spokenSessionProvider.notifier);
      expect(account.destination, XmSite.login);
      account.checking();
      expect(root.read(spokenSessionProvider), SpokenSession.checking);
      account.verified();
      expect(root.read(spokenSessionProvider), SpokenSession.current);
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getKeys(), hasLength(1));
      expect(prefs.get(prefs.getKeys().single), true);
      root.dispose();
      root = create();
      addTearDown(root.dispose);
      account = root.read(spokenSessionProvider.notifier);
      expect(root.read(spokenSessionProvider), SpokenSession.remembered);
      expect(account.destination, XmSite.subscriptions);
      account.checking();
      account.unconfirmed();
      expect(root.read(spokenSessionProvider), SpokenSession.remembered);
      account.checking();
      account.redirected();
      expect(root.read(spokenSessionProvider), SpokenSession.expired);
      expect(account.destination, XmSite.login);
    },
  );
  test('reader is unavailable on sign-in, payments, unrelated domains and for invalid commands', () {
    for (final action in SiteAction.values) {
      expect(siteRequest(XmSite.login, action), isNull);
      expect(
        siteRequest(Uri.https('www.ximalaya.com', '/pay'), action),
        isNull,
      );
      expect(
        siteRequest(Uri.https('app.invalid', '/sound/381'), action),
        isNull,
      );
    }
    expect(siteRequest(XmSite.home, SiteAction.seek, seconds: -1), isNull);
    expect(
      siteRequest(
        XmSite.home,
        SiteAction.selectEpisode,
        episode: const SpokenRef(SpokenKind.album, 315),
      ),
      isNull,
    );
    final source = siteRequest(XmSite.subscriptions, SiteAction.catalog)!;
    for (final banned in [
      'document.cookie',
      'localStorage',
      'sessionStorage',
      'fetch(',
      'XMLHttpRequest',
      'audio.src',
      'audio.currentSrc',
      'eval(',
    ]) {
      expect(source, isNot(contains(banned)));
    }
  });
  testWidgets('stale status after a navigation cannot revive an old episode', (
    t,
  ) async {
    final service = SpokenTransport();
    final late = Completer<Map?>();
    service.attach((op, {episode, seconds}) => late.future, showSite: () {});
    await t.pump(const Duration(milliseconds: 250));
    service.detach();
    service.attach(
      (op, {episode, seconds}) async => signal(title: '新节目'),
      showSite: () {},
    );
    await t.pump(const Duration(milliseconds: 250));
    expect(service.media?.title, '新节目');
    late.complete(signal(title: '旧节目'));
    await t.pump();
    expect(service.media?.title, '新节目');
    service.dispose();
  });
  for (final size in [
    const Size(320, 568),
    const Size(720, 350),
    const Size(836, 1200),
    const Size(1280, 820),
  ]) {
    testWidgets('spoken content opens, seeks and dismisses on $size', (
      t,
    ) async {
      final app = await FlowTestApp.open(
        t,
        size: size,
        platform: TargetPlatform.android,
        withInitialTrack: false,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      t.view.viewPadding = const FakeViewPadding(top: 42, bottom: 32);
      t.view.padding = const FakeViewPadding(top: 42, bottom: 32);
      final service = app.state.read(spokenTransportProvider);
      final messages = <SiteAction>[];
      service.attach((op, {episode, seconds}) async {
        if (op == SiteAction.status) return signal();
        messages.add(op);
        return {'ok': true};
      }, showSite: () {});
      await t.pump(const Duration(milliseconds: 330));
      unawaited(
        rootNavigatorKey.currentState!.push(
          PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(padding: const EdgeInsets.only(top: 106)),
              child: const Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 38,
                    child: SpokenTransportBar(),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await app.run(770);
      final artwork = find.byKey(const ValueKey('spoken-cover'));
      expect(artwork, findsOneWidget);
      final node = t.element(artwork);
      final original = t.getRect(artwork);
      await t.tap(artwork);
      await app.run(1050);
      expect(t.element(artwork), same(node));
      expect(t.getSize(artwork).width, greaterThan(original.width));
      final full = find.byKey(const ValueKey('spoken-expanded-controls'));
      expect(full, findsOneWidget);
      expect(t.getRect(full).bottom, lessThanOrEqualTo(size.height - 32));
      final collapse = t.getRect(find.byKey(const ValueKey('spoken-collapse')));
      expect(collapse.top, inInclusiveRange(42.0, 68.0));
      expect(t.getRect(full).overlaps(t.getRect(artwork)), isFalse);
      await t.tap(find.byKey(const ValueKey('spoken-plus15')));
      await app.run(400);
      expect(messages, contains(SiteAction.seek));
      await t.tap(find.byKey(const ValueKey('spoken-collapse')));
      await app.run(1100);
      expect(t.getRect(artwork), original);
      rootNavigatorKey.currentState!.pop();
      await app.close();
    });
  }

  testWidgets(
    'a blocked trial clears reported progress and hands the page back once',
    (t) async {
      var stopped = false;
      var shows = 0;
      final transport = SpokenTransport();
      transport.attach(
        (op, {episode, seconds}) async => stopped
            ? <String, dynamic>{'guarded': true}
            : signal(playing: true),
        showSite: () => shows++,
      );
      await t.pump(const Duration(milliseconds: 240));
      expect(transport.media?.playing, true);
      stopped = true;
      await t.pump(const Duration(milliseconds: 480));
      expect(transport.media, isNull);
      expect(shows, 1);
      await t.pump(const Duration(seconds: 2));
      expect(shows, 1);
      transport.dispose();
    },
  );

  testWidgets(
    'an unchanged playing indication times out without advancing the clock',
    (t) async {
      final transport = SpokenTransport();
      var handedOff = false;
      transport.attach(
        (op, {episode, seconds}) async => signal(playing: true, position: 0),
        showSite: () => handedOff = true,
      );
      for (int i = 0; i < 24; i++) {
        await t.pump(const Duration(milliseconds: 410));
      }
      expect(transport.waiting, true);
      expect(transport.media?.position, Duration.zero);
      expect(handedOff, true);
      transport.dispose();
    },
  );
}
