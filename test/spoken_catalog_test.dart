import 'dart:convert';

import 'package:flowmusic/core/spoken/catalog.dart';
import 'package:flowmusic/core/spoken/ximalaya_site.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final search = XmSite.search('天文');
  test(
    'only supported pages are eligible, excluding login and member checks',
    () {
      expect(canReadCatalog(search), true);
      expect(canReadCatalog(XmSite.subscriptions), true);
      expect(canReadCatalog(XmSite.home), true);
      expect(canReadCatalog(XmSite.login), false);
      expect(
        canReadCatalog(Uri.parse('https://www.ximalaya.com/my/wallet')),
        false,
      );
      expect(
        canReadCatalog(Uri.parse('https://www.ximalaya.com/passport')),
        false,
      );
      expect(
        canReadCatalog(Uri.parse('https://www.ximalaya.com.evil.test/album/1')),
        false,
      );
    },
  );

  test(
    'visible results keep distinct album and episode IDs, with safe images',
    () {
      final payload = jsonEncode({
        'kind': 'search',
        'label': '天文',
        'rows': [
          {
            'key': 'album/61',
            'title': '星空大会',
            'image': 'https://imagev2.xmcdn.com/storages/0/img.jpg?source=abc',
          },
          {'key': 'album/61', 'title': '重复'},
          {
            'key': 'sound/61',
            'title': '第 1 集',
            'image': 'https://malicious.test/photo',
            'duration': '01:02:03',
          },
          {'key': 'album/0', 'title': '无效'},
          {'key': '../bad', 'title': '无效'},
          {'key': 'album/45', 'title': ''},
        ],
      });
      final page = SpokenCatalog.decode(payload, search)!;
      expect(page.albums.single.title, '星空大会');
      expect(
        page.albums.single.cover,
        'https://imagev2.xmcdn.com/storages/0/img.jpg',
      );
      expect(page.episodes.single.cover, isNull);
      expect(
        page.episodes.single.duration,
        const Duration(hours: 1, minutes: 2, seconds: 3),
      );
      expect(SpokenCatalog.decode(payload, XmSite.login), isNull);
      expect(SpokenCatalog.decode(payload, XmSite.subscriptions), isNull);
      expect(SpokenCatalog.decode('not json', search), isNull);
    },
  );

  test('an album cannot be replaced by a late scrape of a different album', () {
    final url = const SpokenRef(SpokenKind.album, 177).url;
    final payload = {
      'kind': 'album',
      'key': 'album/159',
      'title': '另一本书',
      'rows': [],
    };
    expect(SpokenCatalog.decode(payload, url), isNull);
    expect(
      SpokenCatalog.decode({...payload, 'key': 'album/177'}, url)?.title,
      '另一本书',
    );
  });
}
