import 'dart:convert';

import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/core/update/release_feed.dart';
import 'package:flowmusic/core/update/update_controller.dart';
import 'package:flowmusic/features/settings/settings_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets(
    'a manual check can find an ignored version without downloading it',
    (t) async {
      final calls = <Uri>[];
      final feed = ReleaseFeed(
        current: '1.7.0',
        target: UpdateTarget.android,
        client: () => MockClient((request) async {
          calls.add(request.url);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'tag_name': 'v1.7.1',
                'body': '改进歌词滚动',
                'assets': [
                  {
                    'name': 'FlowMusic-1.7.1-13-Android.apk',
                    'size': 1200000,
                    'digest': 'sha256:${"a" * 64}',
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final app = await FlowTestApp.open(
        t,
        size: const Size(344, 640),
        platform: TargetPlatform.android,
        updates: feed,
      );
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final ctrl = app.state.read(appUpdateProvider.notifier);
      final auto = app.state.read(automaticChecksProvider.notifier);
      await auto.setEnabled(false);
      await ctrl.check(silent: true);
      expect(calls, isEmpty);
      expect(
        app.state.read(sharedPreferencesProvider).getBool(AutomaticChecks.key),
        isFalse,
      );
      await app.go(FlowTab.settings);

      Future<void> end() async {
        final scroll = t
            .stateList<ScrollableState>(
              find.descendant(
                of: find.byType(SettingsPage),
                matching: find.byType(Scrollable),
              ),
            )
            .firstWhere(
              (s) =>
                  s.position.axis == Axis.vertical &&
                  s.position.maxScrollExtent > 0,
            );
        for (var i = 0; i < 3; i++) {
          scroll.position.jumpTo(scroll.position.maxScrollExtent);
          await app.run(240);
        }
      }

      await end();
      final action = find.byKey(const ValueKey('update-action'));
      await t.tap(action);
      await app.run(800);
      expect(find.text('下载更新'), findsOneWidget);
      expect(find.text('改进歌词滚动'), findsOneWidget);
      expect(calls, hasLength(1));
      expect(ctrl.shouldNotify, isTrue);
      await end();
      await t.tap(find.text('忽略此版本'));
      await app.run(800);
      expect(ctrl.shouldNotify, isFalse);
      expect(find.text('检查更新'), findsOneWidget);
      await t.tap(action);
      await app.run(850);
      expect(find.text('下载更新'), findsOneWidget);
      expect(ctrl.shouldNotify, isFalse);
      expect(calls, hasLength(2));
      expect(
        calls.every((url) => url.path.endsWith('/releases/latest')),
        isTrue,
      );
      await app.close();
    },
  );
}
