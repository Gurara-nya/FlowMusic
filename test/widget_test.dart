import 'package:flowmusic/app.dart';
import 'package:flowmusic/core/models/lyric_models.dart';
import 'package:flowmusic/core/providers/netease_crypto.dart';
import 'package:flowmusic/core/settings/app_settings.dart';
import 'package:flowmusic/design_system/cover_flow_view.dart';
import 'package:flowmusic/features/shell/glass_chrome.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
    test('parses NetEase YRC word-synced lyrics with translation and romaji', () {
      const yrc = '[0,1000](0,500,0)作词 : 某人\n'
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
    });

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

  group('AdaptiveShell responsive layout tests', () {
    Future<SharedPreferences> initMockPrefs() async {
      SharedPreferences.setMockInitialValues({});
      return SharedPreferences.getInstance();
    }

    testWidgets('Android portrait renders GlassBottomTabBar', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = await initMockPrefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const FlowMusicApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(GlassBottomTabBar), findsOneWidget);
      expect(find.byType(DesktopGlassSidebar), findsNothing);
    });

    testWidgets('Android landscape renders LandscapeThreeCapsuleBar and CoverFlow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(852, 393);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = await initMockPrefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const FlowMusicApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(LandscapeThreeCapsuleBar), findsOneWidget);
      expect(find.byType(CoverFlowView), findsOneWidget);
    });

    testWidgets('Windows wide desktop renders DesktopGlassSidebar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final prefs = await initMockPrefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const FlowMusicApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(DesktopGlassSidebar), findsOneWidget);
      expect(find.text('流光音乐'), findsOneWidget);
    });
  });
}
