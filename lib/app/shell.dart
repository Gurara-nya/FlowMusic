import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/music_models.dart';
import '../core/player/player_controller.dart';
import '../core/settings/app_settings.dart';
import '../core/spoken/source.dart';
import '../core/update/update_controller.dart';
import '../features/explore/explore_page.dart';
import '../features/home/home_page.dart';
import '../features/library/library_page.dart';
import '../features/settings/settings_page.dart';
import '../features/settings/update_card.dart';
import '../ui/ui.dart';
import 'floating_controls.dart';
import 'flow_navigation_rail.dart';
import 'navigation_motion.dart';

const double _expandRailAt = 720.0;
const double _leastPageWidth = 360.0;

enum FlowTab {
  home('推荐', MusicGlyphs.home),
  explore('探索', MusicGlyphs.explore),
  library('音乐库', MusicGlyphs.library),
  settings('设置', AppGlyphs.settings);

  const FlowTab(this.label, this.glyph);
  final String label;
  final Glyph glyph;
}

class FlowTabNotifier extends Notifier<FlowTab> {
  @override
  FlowTab build() => FlowTab.home;

  void select(FlowTab next) {
    if (state != next) {
      state = next;
    }
  }
}

final flowTabProvider = NotifierProvider<FlowTabNotifier, FlowTab>(
  FlowTabNotifier.new,
);

/// Single unbroken widget tree across Android Portrait, Android Landscape,
/// and Windows/macOS Desktop. Resizing the window or rotating the phone never
/// unmounts PageStage, scroll positions, or the persistent transport.
class FlowShell extends ConsumerStatefulWidget {
  const FlowShell({super.key});

  static final _navigators = {
    for (final tab in FlowTab.values) tab: GlobalKey<NavigatorState>(),
  };

  static final _spoken = {
    for (final tab in FlowTab.values)
      if (tab != FlowTab.settings) tab: GlobalKey<NavigatorState>(),
  };

  static GlobalKey<NavigatorState> _key(FlowTab tab, FlowSource source) =>
      source == FlowSource.spoken && tab != FlowTab.settings
      ? _spoken[tab]!
      : _navigators[tab]!;

  static Future<void> back(
    FlowTab tab, [
    FlowSource source = FlowSource.music,
  ]) async => _key(tab, source).currentState?.maybePop();

  static bool isStacked(FlowTab tab, [FlowSource source = FlowSource.music]) =>
      _key(tab, source).currentState?.canPop() ?? false;

  @override
  ConsumerState<FlowShell> createState() => _FlowShellState();
}

class _FlowShellState extends ConsumerState<FlowShell> {
  String? _announced;
  final _motions = {for (final tab in FlowTab.values) tab: NavigationMotion()};
  final _spokenMotions = {
    for (final tab in FlowTab.values)
      if (tab != FlowTab.settings) tab: NavigationMotion(),
  };

  @override
  void dispose() {
    for (final m in _motions.values) {
      m.dispose();
    }
    for (final m in _spokenMotions.values) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      appUpdateProvider.select(
        (s) => s.phase == UpdatePhase.available ? s.release?.version : null,
      ),
      (old, version) {
        if (version == null ||
            _announced == version ||
            ref.read(flowTabProvider) == FlowTab.settings) {
          return;
        }
        if (!ref.read(appUpdateProvider.notifier).shouldNotify) return;
        _announced = version;
        BannerHost.maybeOf(context)?.show(
          '流光音乐 $version 可用，点此查看',
          onTap: () {
            if (mounted) showUpdateSheet(context);
          },
        );
      },
    );
    final mobile = ViewScope.isMobileOf(context);
    final size = ViewScope.sizeOf(context);
    final width = size.width;
    final tab = ref.watch(flowTabProvider);
    final source = ref.watch(flowSourceProvider);
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.hasTrack),
    );
    final pageColor = SurfaceLevel.page.colorOf(context.colorScheme);

    void selectIndex(int index) {
      final next = FlowTab.values[index];
      if (next == tab) {
        FlowShell._key(
          tab,
          source,
        ).currentState?.popUntil((route) => route.isFirst);
      } else {
        ref.read(flowTabProvider.notifier).select(next);
      }
    }

    return PopGuard(
      onPop: (context) async {
        final navigator = FlowShell._key(tab, source).currentState;
        if (navigator != null && await navigator.maybePop()) {
          return false;
        }
        if (tab != FlowTab.home) {
          ref.read(flowTabProvider.notifier).select(FlowTab.home);
        } else {
          await SystemNavigator.pop();
        }
        return false;
      },
      child: ColoredBox(
        color: pageColor,
        child: Row(
          children: [
            SpringReveal(
              axis: Axis.horizontal,
              alignment: Alignment.centerRight,
              visible: !mobile,
              child: _FlowSidebar(
                tab: tab,
                canExpand: width >= _expandRailAt,
                onSelected: selectIndex,
              ),
            ),
            Expanded(
              child: Roomy(
                least: math.min(width, _leastPageWidth),
                child: FloatingControls(
                  mobile: mobile,
                  depth: tab != FlowTab.settings && source == FlowSource.spoken
                      ? _spokenMotions[tab]!.depth
                      : _motions[tab]!.depth,
                  hasTrack: hasTrack,
                  navigation: NavigationDock(
                    horizontalMargin: FlowGeometry.edge,
                    maxWidth: FlowGeometry.maxDock,
                    destinations: [
                      for (final item in FlowTab.values)
                        NavigationDockDestination(
                          glyph: item.glyph,
                          label: item.label,
                        ),
                    ],
                    selectedIndex: tab.index,
                    onSelected: selectIndex,
                  ),
                  child: PageStage(
                    index: tab.index,
                    itemCount: FlowTab.values.length,
                    axis: mobile ? Axis.horizontal : Axis.vertical,
                    retainDuringTransition: (index, entering) =>
                        !entering || index == FlowTab.settings.index,
                    pageBuilder: (context, index, active) {
                      final item = FlowTab.values[index];
                      return _TabHostPage(
                        tab: item,
                        active: active,
                        motion: _motions[item]!,
                        spokenMotion: _spokenMotions[item],
                        navigatorKey: FlowShell._navigators[item]!,
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FlowSidebar extends ConsumerWidget {
  const _FlowSidebar({
    required this.tab,
    required this.canExpand,
    required this.onSelected,
  });

  final FlowTab tab;
  final bool canExpand;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expanded = ref.watch(
      appSettingsProvider.select((s) => s.sidebarExpanded),
    );
    return Surface(
      color: SurfaceLevel.page.colorOf(context.colorScheme),
      child: MediaQuery.removePadding(
        context: context,
        removeRight: true,
        child: FlowNavigationRail(
          selected: tab.index,
          expanded: canExpand && expanded,
          onSelected: onSelected,
          onToggle: canExpand
              ? () => ref
                    .read(appSettingsProvider.notifier)
                    .toggleSidebarExpanded()
              : null,
          windowInset: Platform.isMacOS ? 28 : 0,
        ),
      ),
    );
  }
}

class _TabHostPage extends ConsumerStatefulWidget {
  const _TabHostPage({
    required this.tab,
    required this.active,
    required this.navigatorKey,
    required this.motion,
    this.spokenMotion,
  });

  final FlowTab tab;
  final bool active;
  final GlobalKey<NavigatorState> navigatorKey;
  final NavigationMotion motion;
  final NavigationMotion? spokenMotion;

  @override
  ConsumerState<_TabHostPage> createState() => _TabHostPageState();
}

class _TabHostPageState extends ConsumerState<_TabHostPage> {
  final _heroes = HeroController();
  final _spokenHeroes = HeroController();

  Widget _createRootPage() => switch (widget.tab) {
    FlowTab.home => const HomePage(),
    FlowTab.explore => const ExplorePage(),
    FlowTab.library => const LibraryPage(),
    FlowTab.settings => const SettingsPage(),
  };

  late final Widget _musicPage = _createRootPage();
  late final Widget _spokenPage = _createRootPage();

  FocusNode? _heldFocus;

  @override
  void didUpdateWidget(_TabHostPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (!widget.active) {
      final focus = FocusManager.instance.primaryFocus;
      final owner = focus?.context
          ?.findAncestorStateOfType<_TabHostPageState>();
      _heldFocus = owner == this ? focus : null;
      return;
    }
    if (_heldFocus case final held?) {
      _heldFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active && (held.context?.mounted ?? false)) {
          held.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = ProviderScope(
      overrides: [
        browsePlatformProvider.overrideWithValue(MusicPlatformId.netease),
      ],
      child: BarredNavigator(
        key: widget.navigatorKey,
        // Both navigators sit below the floating transport, even on a tablet.
        barred: true,
        observers: [widget.motion, _heroes],
        pages: [RootPage(child: PageFocusScope(child: _musicPage))],
        onDidRemovePage: (_) {},
      ),
    );
    return PageActivityScope(
      isActive: widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: ExcludeFocus(
          excluding: !widget.active,
          child: KeyboardInsetHold(
            child: widget.tab == FlowTab.settings
                ? music
                : _SourcePages(
                    tab: widget.tab,
                    music: music,
                    spoken: ProviderScope(
                      overrides: [
                        browsePlatformProvider.overrideWithValue(
                          MusicPlatformId.ximalaya,
                        ),
                      ],
                      child: BarredNavigator(
                        key: FlowShell._spoken[widget.tab],
                        barred: true,
                        observers: [?widget.spokenMotion, _spokenHeroes],
                        pages: [
                          RootPage(child: PageFocusScope(child: _spokenPage)),
                        ],
                        onDidRemovePage: (_) {},
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Each source owns its own routes and search layer, mounting the exact same
/// UI pages (`HomePage`, `ExplorePage`, `LibraryPage`) over separate providers.
class _SourcePages extends ConsumerWidget {
  const _SourcePages({
    required this.tab,
    required this.music,
    required this.spoken,
  });
  final FlowTab tab;
  final Widget music;
  final Widget spoken;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(flowSourceProvider);
    return PageStage(
      index: source.index,
      itemCount: FlowSource.values.length,
      axis: Axis.horizontal,
      distance: 24,
      retainDuringTransition: (_, entering) => !entering,
      pageBuilder: (context, index, active) => TickerMode(
        enabled: active,
        child: ExcludeFocus(
          excluding: !active,
          child: index == FlowSource.music.index ? music : spoken,
        ),
      ),
    );
  }
}
