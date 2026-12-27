import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/features/library/ximalaya_web.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);
  test('the login destination is first-party and always returns to web subscriptions', () {
    final url = XimalayaWeb.login;
    expect(url.scheme, 'https');
    expect(url.host, 'passport.ximalaya.com');
    expect(url.path, '/page/web/login');
    expect(url.queryParameters, {
      'fromUri': XimalayaWeb.subscriptions.toString(),
    });
    expect(
      XimalayaWeb.subscriptions.toString(),
      'https://www.ximalaya.com/my/subscribed',
    );
    final search = XimalayaWeb.search(
      '测试 / ?fromUri=https://example.invalid#private',
    );
    expect(search.host, 'www.ximalaya.com');
    expect(search.query, isEmpty);
    expect(search.fragment, isEmpty);
    expect(
      search.pathSegments.last,
      '测试 / ?fromUri=https://example.invalid#private',
    );
  });

  testWidgets(
    'the web entry does not claim a native login or collect credentials',
    (t) async {
      final app = await FlowTestApp.open(
        t,
        size: FlowTestApp.phone,
        platform: TargetPlatform.android,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.go(FlowTab.library);
      await t.tap(find.byKey(const ValueKey('ximalaya-web')));
      await app.run(780);
      expect(find.text('在官网登录'), findsOneWidget);
      expect(find.text('我的订阅'), findsOneWidget);
      expect(find.text('已绑定'), findsNothing);
      expect(find.textContaining('Cookie'), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).obscureText,
        isFalse,
      );
      await app.close();
    },
  );

  testWidgets(
    'the tablet portal blocks the transport and returns to the same tab',
    (t) async {
      final app = await FlowTestApp.open(t, platform: TargetPlatform.android);
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await app.go(FlowTab.library);
      final sleeve = find.byKey(const ValueKey('player-sleeve')).hitTestable();
      expect(sleeve, findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ximalaya-web')));
      await app.run(900);
      expect(rootNavigatorKey.currentState!.canPop(), isTrue);
      expect(sleeve, findsNothing);
      expect(find.text('在官网登录').hitTestable(), findsOneWidget);
      await t.binding.handlePopRoute();
      await app.run(920);
      expect(rootNavigatorKey.currentState!.canPop(), isFalse);
      expect(sleeve, findsOneWidget);
      expect(app.state.read(flowTabProvider), FlowTab.library);
      await app.close();
    },
  );
}
