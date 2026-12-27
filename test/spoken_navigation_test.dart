import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only HTTPS pages on the official player and sign-in hosts open', () {
    expect(XmSite.allows(XmSite.login), true);
    expect(XmSite.allows(XmSite.subscriptions), true);
    for (final url in [
      'http://www.ximalaya.com/sound/1',
      'https://www.ximalaya.com.evil.test/',
      'https://www.ximalaya.com@elsewhere.example/',
      'https://account@www.ximalaya.com/sound/1',
      'https://passport.ximalaya.com:1234/',
      'javascript:alert(1)',
      'data:text/html,test',
      'file:///private',
    ]) {
      expect(XmSite.allows(Uri.parse(url)), false, reason: url);
    }
    expect(XmSite.playbackPage(XmSite.login), false);
    expect(XmSite.playbackPage(Uri.https('www.ximalaya.com', '/login')), false);
    expect(
      XmSite.playbackPage(Uri.https('www.ximalaya.com', '/sound/2903')),
      true,
    );
  });

  test('only canonical public episode and album references can be saved', () {
    final url = Uri.parse(
      'https://m.ximalaya.com/sound/9382?fromUri=secret#fragment',
    );
    final ref = XmSite.reference(url)!;
    expect(ref.id, 9382);
    expect(ref.kind, SpokenKind.episode);
    expect(ref.url.toString(), 'https://www.ximalaya.com/sound/9382');
    expect(
      XmSite.reference(Uri.parse('https://www.ximalaya.com/album/9382'))!.key,
      isNot(ref.key),
    );
    expect(XmSite.reference(XmSite.login), isNull);
    expect(XmSite.reference(XmSite.subscriptions), isNull);
    expect(XmSite.reference(Uri.parse('https://bad.test/sound/9382')), isNull);
    expect(
      XmSite.reference(Uri.parse('https://www.ximalaya.com/sound/0')),
      isNull,
    );
    expect(
      XmSite.reference(Uri.parse('https://www.ximalaya.com/sound/72/path')),
      isNull,
    );
  });

  test('minimise preserves the session and new destinations are explicit', () {
    final root = ProviderContainer();
    addTearDown(root.dispose);
    final portal = root.read(spokenWindowProvider.notifier);
    expect(root.read(spokenWindowProvider).created, false);
    portal.open(XmSite.login);
    final revision = root.read(spokenWindowProvider).revision;
    portal.hide();
    expect(root.read(spokenWindowProvider).created, true);
    expect(root.read(spokenWindowProvider).visible, false);
    portal.show();
    expect(root.read(spokenWindowProvider).revision, revision);
    portal.open(XmSite.subscriptions);
    expect(root.read(spokenWindowProvider).revision, revision + 1);
    portal.open(Uri.parse('https://unrelated.example'));
    expect(root.read(spokenWindowProvider).request, XmSite.subscriptions);
    portal.close();
    expect(root.read(spokenWindowProvider).created, false);
  });

  test(
    'layout never redirects a login or a personal page to the mobile homepage',
    () {
      for (final url in [XmSite.login, XmSite.subscriptions]) {
        expect(XmSite.canChangeLayout(url), false);
        expect(XmSite.forLayout(url, mobile: true), url);
      }
      final keyword = XmSite.search('播客 / 讲座');
      final page = XmSite.forLayout(keyword, mobile: true);
      expect(page.host, 'm.ximalaya.com');
      expect(page.pathSegments.last, '播客 / 讲座');
      expect(XmSite.forLayout(page, mobile: false), keyword);
    },
  );
}
