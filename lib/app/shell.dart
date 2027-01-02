import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models/music_models.dart';
import '../core/player/player_controller.dart';
import '../core/player/recent_history_sync.dart';
import '../core/settings/app_settings.dart';
import '../core/update/update_controller.dart';
import '../features/home/home_page.dart';
import '../features/platform/platform_hub_pages.dart';
import '../features/settings/settings_page.dart';
import '../features/settings/update_card.dart';
import '../ui/ui.dart';
import 'floating_controls.dart';
import 'flow_navigation_rail.dart';
import 'navigation_motion.dart';

const double _expandRailAt = 720.0;
const double _leastPageWidth = 360.0;

enum FlowTab {
  home('首页', MusicGlyphs.home),
  netease('网易云', MusicGlyphs.musicNote),
  ximalaya('喜马拉雅', MusicGlyphs.headphones),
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

  static Future<void> back(FlowTab tab, [Object? _]) async =>
      _navigators[tab]?.currentState?.maybePop();

  static bool isStacked(FlowTab tab, [Object? _]) =>
      _navigators[tab]?.currentState?.canPop() ?? false;

  @override
  ConsumerState<FlowShell> createState() => _FlowShellState();
}

class _FlowShellState extends ConsumerState<FlowShell> {
  String? _announced;
  final _motions = {for (final tab in FlowTab.values) tab: NavigationMotion()};

  @override
  void dispose() {
    for (final m in _motions.values) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Eagerly mount startup cloud history & breakpoint sync on frame zero.
    ref.watch(recentHistorySyncProvider.select((_) => true));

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
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.hasTrack),
    );
    final pageColor = SurfaceLevel.page.colorOf(context.colorScheme);

    void selectIndex(int index) {
      final next = FlowTab.values[index];
      if (next == tab) {
        FlowShell._navigators[tab]?.currentState?.popUntil(
          (route) => route.isFirst,
        );
      } else {
        ref.read(flowTabProvider.notifier).select(next);
      }
    }

    return PopGuard(
      onPop: (context) async {
        final navigator = FlowShell._navigators[tab]?.currentState;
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
                  depth: _motions[tab]!.depth,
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
  });

  final FlowTab tab;
  final bool active;
  final GlobalKey<NavigatorState> navigatorKey;
  final NavigationMotion motion;

  @override
  ConsumerState<_TabHostPage> createState() => _TabHostPageState();
}

class _TabHostPageState extends ConsumerState<_TabHostPage> {
  final _heroes = HeroController();

  late final Widget _rootPage = switch (widget.tab) {
    FlowTab.home => const HomePage(),
    FlowTab.netease => const NeteaseHubPage(),
    FlowTab.ximalaya => const XimalayaHubPage(),
    FlowTab.settings => const SettingsPage(),
  };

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
    final platform = widget.tab == FlowTab.ximalaya
        ? MusicPlatformId.ximalaya
        : MusicPlatformId.netease;
    return PageActivityScope(
      isActive: widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: ExcludeFocus(
          excluding: !widget.active,
          child: KeyboardInsetHold(
            child: ProviderScope(
              overrides: [browsePlatformProvider.overrideWithValue(platform)],
              child: BarredNavigator(
                key: widget.navigatorKey,
                barred: true,
                observers: [widget.motion, _heroes],
                pages: [RootPage(child: PageFocusScope(child: _rootPage))],
                onDidRemovePage: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }
}
