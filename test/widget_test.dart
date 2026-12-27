import 'package:flowmusic/app/shell.dart';
import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/providers/netease_crypto.dart';
import 'package:flowmusic/design_system/cover_flow_view.dart';
import 'package:flowmusic/features/detail/collection_detail_page.dart';
import 'package:flowmusic/features/player/now_playing_page.dart';
import 'package:flowmusic/ui/ui.dart';
import 'package:flowmusic/widgets/mini_player_dock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test_app.dart';

void main() {
  setUpAll(loadFonts);

  group('NeteaseCrypto pure-Dart tests', () {
    test('weapi generates non-empty base64 params and 256-hex encSecKey', () {
      final res = NeteaseCrypto.weapi({'s': '流光', 'limit': 10});
      expect(res['params'], isNotNull);
      expect(res['params']!.isNotEmpty, isTrue);
      expect(res['encSecKey']?.length, equals(256));
    });

    test('eapi generates uppercase hex ciphertext', () {
      final res = NeteaseCrypto.eapi('/api/song/lyric/v1', {'id': 186016});
      final params = res['params'] ?? '';
      expect(params.isNotEmpty, isTrue);
      expect(RegExp(r'^[0-9A-F]+$').hasMatch(params), isTrue);
    });
  });

  group('LyricsParser multi-format tests', () {
    test(
      'parses NetEase YRC word-synced lyrics with translation and romaji',
      () {
        const yrc =
            '[0,1000](0,500,0)作词 : 某人\n'
            '[12000,2400](12000,800,0)流(12800,800,0)光(13600,800,0)溢彩';
        const tlyric = '[00:12.000]Flowing brilliance';
        const romalrc = '[00:12.000]ryuukou';

        final parsed = LyricsParser.fromNeteasePayload(
          yrc: yrc,
          tlyric: tlyric,
          romalrc: romalrc,
        );

        expect(parsed.source, LyricsSourceKind.neteaseYrc);
        expect(parsed.lines.length, 1);
        final line = parsed.lines.first;
        expect(line.text, '流光溢彩');
        expect(line.isWordSynced, isTrue);
        expect(line.words.length, 3);
        expect(line.words[1].progressAt(13200), closeTo(0.5, 0.01));
        expect(line.translation, 'Flowing brilliance');
        expect(line.romanization, 'ryuukou');
        expect(parsed.activeLineIndex(12500), 0);
      },
    );

    test('parses AMLL TTML word-synced XML lyrics', () {
      const ttml = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body>
    <div>
      <p begin="00:15.000" end="00:18.000">
        <span begin="00:15.000" end="00:16.000">Hello </span>
        <span begin="00:16.000" end="00:18.000">World</span>
        <span ttm:role="x-translation">你好世界</span>
      </p>
    </div>
  </body>
</tt>
''';
      final parsed = LyricsParser.fromAmllTtml(ttml);
      expect(parsed, isNotNull);
      expect(parsed!.source, LyricsSourceKind.amllTtml);
      expect(parsed.lines.single.text, 'Hello World');
      expect(parsed.lines.single.translation, '你好世界');
      expect(parsed.lines.single.words.length, 2);
    });
  });

  group('Continuous spring physics & SteadyTickers tests', () {
    test(
      'SpringScalar & StepClock preserve velocity and clamp stalled frames',
      () {
        final clock = StepClock();
        expect(clock.advance(Duration.zero), 0);
        expect(clock.advance(const Duration(microseconds: 6944)), .006944);
        // A 500ms stalled frame must be clamped to longestStep (~33.3ms), never exploding
        expect(
          clock.advance(const Duration(milliseconds: 500)),
          closeTo(longestStep.inMicroseconds / 1e6, 0.0001),
        );

        final scalar = SpringScalar(-100, 0);
        for (var i = 0; i < 6; i++) {
          scalar.step(1 / 60, Springs.layout);
        }
        final midX = scalar.x;
        final midV = scalar.v;
        expect(midV, greaterThan(50));

        // Redirecting target midway adds displacement while keeping exact velocity v
        scalar.x += 100;
        expect(scalar.v, equals(midV));
        expect(scalar.x, closeTo(midX + 100, 0.0001));
      },
    );

    testWidgets('SpringValue reverses smoothly mid-flight without jumping', (
      tester,
    ) async {
      late SpringValue spring;
      await tester.pumpWidget(_SpringProbe(onCreated: (s) => spring = s));

      spring.target = 1.0;
      await tester.pump();
      expect(spring.value, 0, reason: 'No elapsed vsync time at frame zero');
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final midPos = spring.value;
      expect(midPos, greaterThan(0.1));
      expect(midPos, lessThan(0.95));

      // Reverse target mid-flight: position stays exact on reversal frame
      final midVelocity = spring.velocity;
      spring.target = 0.0;
      expect(spring.value, equals(midPos));
      expect(spring.velocity, midVelocity);

      // Next 16ms frame carries forward momentum smoothly without snapping
      await tester.pump(const Duration(milliseconds: 16));
      expect((spring.value - midPos).abs(), lessThan(0.25));

      for (var i = 0; i < 65; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(spring.value, closeTo(0.0, 0.01));
    });
  });

  group('JumpWatch frame-by-frame UI continuity tests', () {
    for (final tab in FlowTab.values) {
      testWidgets(
        '${tab.name} tab stays continuous when window is dragged narrow and wide again',
        (tester) async {
          final app = await FlowTestApp.open(tester);
          await app.go(tab);
          app.forget();

          for (final width in [900.0, 560.0, 900.0, 1280.0]) {
            await app.dragTo(width);
            app.expectSmooth('${tab.name} dragged to $width');
          }
          await app.close();
        },
      );
    }

    testWidgets(
      'desktop & mobile tab transitions have zero single-frame jumps',
      (tester) async {
        final desktop = await FlowTestApp.open(tester, size: FlowTestApp.wide);
        for (final tab in [
          FlowTab.explore,
          FlowTab.library,
          FlowTab.settings,
          FlowTab.home,
        ]) {
          await desktop.go(tab);
          desktop.expectSmooth('desktop switch to ${tab.name}');
        }
        await desktop.close();

        final mobile = await FlowTestApp.open(
          tester,
          size: FlowTestApp.phone,
          platform: TargetPlatform.android,
        );
        expect(find.byType(NavigationDock), findsOneWidget);
        expect(find.byType(PersistentMiniPlayerHost), findsOneWidget);
        for (final tab in [
          FlowTab.explore,
          FlowTab.library,
          FlowTab.settings,
          FlowTab.home,
        ]) {
          await mobile.go(tab);
          mobile.expectSmooth('mobile switch to ${tab.name}');
        }
        await mobile.close();
      },
    );

    testWidgets(
      'PersistentMiniPlayerHost zooms smoothly into NowPlayingPage and closes back',
      (tester) async {
        final app = await FlowTestApp.open(
          tester,
          size: FlowTestApp.phone,
          platform: TargetPlatform.android,
        );

        await tester.tap(find.text('流光序曲').last);
        await app.run(900);
        expect(find.byType(NowPlayingPage), findsOneWidget);
        app.expectSmooth('Mini-Player OpenContainer.zoom into NowPlayingPage');

        // Close NowPlayingPage back into the persistent Mini-Player capsule
        rootNavigatorKey.currentState!.pop();
        await app.run(900);
        expect(find.byType(NowPlayingPage), findsNothing);
        app.expectSmooth('NowPlayingPage shrink back to Mini-Player capsule');

        await app.close();
      },
    );

    testWidgets(
      'PlaylistZoomCard morphs into CollectionDetailPage while persistent Mini-Player glides down without unmounting',
      (tester) async {
        final app = await FlowTestApp.open(
          tester,
          size: FlowTestApp.phone,
          platform: TargetPlatform.android,
        );

        final miniHostElementBefore = tester.element(
          find.byType(PersistentMiniPlayerHost),
        );

        await tester.tap(find.text('深夜光学氛围精选').first);
        await app.run(950);
        expect(find.byType(CollectionDetailPage), findsOneWidget);

        // Verify the exact same PersistentMiniPlayerHost Element stayed mounted!
        final miniHostElementDuring = tester.element(
          find.byType(PersistentMiniPlayerHost),
        );
        expect(same(miniHostElementBefore, miniHostElementDuring), isTrue);
        app.expectSmooth('PlaylistZoomCard open CollectionDetailPage');

        await FlowShell.back(FlowTab.home);
        await app.run(950);
        app.expectSmooth('CollectionDetailPage pop back to HomePage');

        await app.close();
      },
    );

    testWidgets(
      'Android landscape auto-activates 3D CoverFlowView with continuous spring drag',
      (tester) async {
        final app = await FlowTestApp.open(
          tester,
          size: FlowTestApp.landscapePhone,
          platform: TargetPlatform.android,
        );

        expect(find.byType(CoverFlowView), findsOneWidget);

        // Drag horizontally frame-by-frame across 3D Cover Flow and verify 0 jumps
        final drag = await tester.startGesture(
          tester.getCenter(find.byType(CoverFlowView)),
        );
        for (var i = 0; i < 15; i++) {
          await drag.moveBy(const Offset(-12, 0));
          await app.run(16);
        }
        await drag.up();
        await app.run(800);
        app.expectSmooth('3D CoverFlowView continuous spring drag');

        await app.close();
      },
    );

    testWidgets('JumpWatch positive control catches instantaneous jump', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final app = await FlowTestApp.open(tester);
      await app.go(FlowTab.explore);
      expect(app.jumps, isNotEmpty);
      await app.close();
    });
  });
}

bool same(Object a, Object b) => identical(a, b);

class _SpringProbe extends StatefulWidget {
  const _SpringProbe({required this.onCreated});

  final ValueChanged<SpringValue> onCreated;

  @override
  State<_SpringProbe> createState() => _SpringProbeState();
}

class _SpringProbeState extends State<_SpringProbe>
    with SingleTickerProviderStateMixin {
  late final SpringValue _spring;

  @override
  void initState() {
    super.initState();
    _spring = SpringValue(
      vsync: SteadyTickers(this),
      value: 0.0,
      spring: Springs.layout,
    );
    widget.onCreated(_spring);
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
