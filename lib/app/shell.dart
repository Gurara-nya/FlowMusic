import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/player/player_controller.dart';
import '../core/settings/app_settings.dart';
import '../features/explore/explore_page.dart';
import '../features/home/home_page.dart';
import '../features/library/library_page.dart';
import '../features/settings/settings_page.dart';
import '../ui/ui.dart';
import '../widgets/mini_player_dock.dart';

const double _maxRailWidth = 860.0;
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

/// Tracks which tabs currently have a pushed detail route above their root page,
/// so NavigationDock smoothly glides out while PersistentMiniPlayerCapsule
/// glides down to hug the bottom safe area without ever unmounting.
class _StackedTabs extends Notifier<Set<FlowTab>> {
  @override
  Set<FlowTab> build() => const {};

  void put(FlowTab tab, {required bool stacked}) =>
      state = stacked ? {...state, tab} : ({...state}..remove(tab));
}

final _stackedTabsProvider = NotifierProvider<_StackedTabs, Set<FlowTab>>(
  _StackedTabs.new,
);

/// Single unbroken widget tree across Android Portrait, Android Landscape,
/// and Windows/macOS Desktop. Resizing the window or rotating the phone never
/// unmounts PageStage, scroll positions, or PersistentMiniPlayerCapsule.
class FlowShell extends ConsumerWidget {
  const FlowShell({super.key});

  static final _navigators = {
    for (final tab in FlowTab.values) tab: GlobalKey<NavigatorState>(),
  };

  static Future<void> back(FlowTab tab) async =>
      _navigators[tab]!.currentState?.maybePop();

  static bool isStacked(FlowTab tab) =>
      _navigators[tab]!.currentState?.canPop() ?? false;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobile = ViewScope.isMobileOf(context);
    final size = ViewScope.sizeOf(context);
    final width = size.width;
    final tab = ref.watch(flowTabProvider);
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.hasTrack),
    );
    final pageColor = SurfaceLevel.page.colorOf(context.colorScheme);
    final isTabStacked = ref.watch(
      _stackedTabsProvider.select((s) => s.contains(tab)),
    );
    final showDock = mobile && !isTabStacked;

    void selectIndex(int index) {
      final next = FlowTab.values[index];
      if (next == tab) {
        _navigators[tab]!.currentState?.popUntil((route) => route.isFirst);
      } else {
        ref.read(flowTabProvider.notifier).select(next);
      }
    }

    return PopGuard(
      onPop: (context) async {
        final navigator = _navigators[tab]!.currentState;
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
            AnimatedVisibility.sidebar(
              visible: !mobile,
              child: _FlowSidebar(
                tab: tab,
                canExpand: width > _maxRailWidth,
                onSelected: selectIndex,
              ),
            ),
            Expanded(
              child: Roomy(
                least: math.min(width, _leastPageWidth),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: !mobile,
                        child: PageStage(
                          index: tab.index,
                          itemCount: FlowTab.values.length,
                          axis: mobile ? Axis.horizontal : Axis.vertical,
                          pageBuilder: (context, index, active) => _TabHostPage(
                            tab: FlowTab.values[index],
                            active: active,
                            navigatorKey: _navigators[FlowTab.values[index]]!,
                          ),
                        ),
                      ),
                    ),

                    // Globally unique persistent Mini-Player + Optical NavigationDock
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PersistentMiniPlayerHost(
                            visible: hasTrack,
                            mobile: mobile,
                            dockVisible: showDock,
                          ),
                          AnimatedVisibility.bottomNavigation(
                            visible: showDock,
                            child: MediaQuery.removePadding(
                              context: context,
                              removeTop: true,
                              removeLeft: true,
                              removeRight: true,
                              child: NavigationDock(
                                destinations: [
                                  for (final t in FlowTab.values)
                                    NavigationDockDestination(
                                      glyph: t.glyph,
                                      label: t.label,
                                    ),
                                ],
                                selectedIndex: tab.index,
                                onSelected: selectIndex,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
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
      color: context.colorScheme.chromeSurface,
      shape: BorderDirectional(end: Divider.createBorderSide(context)),
      child: MediaQuery.removePadding(
        context: context,
        removeRight: true,
        child: NavigationSidebar(
          destinations: [
            for (final t in FlowTab.values)
              SidebarDestination(glyph: t.glyph, label: t.label),
          ],
          selectedIndex: tab.index,
          expanded: canExpand && expanded,
          onSelected: onSelected,
          onToggle: canExpand
              ? () =>
                    ref.read(appSettingsProvider.notifier).toggleSidebarExpanded()
              : null,
          windowControls: Platform.isMacOS ? const Size(78, 4) : Size.zero,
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
  });

  final FlowTab tab;
  final bool active;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  ConsumerState<_TabHostPage> createState() => _TabHostPageState();
}

class _TabHostPageState extends ConsumerState<_TabHostPage> {
  late final _observer = _TabStackObserver((stacked) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(_stackedTabsProvider.notifier)
              .put(widget.tab, stacked: stacked);
        }
      })
      ..ensureVisualUpdate();
  });

  late final Widget _page = switch (widget.tab) {
    FlowTab.home => const HomePage(),
    FlowTab.explore => const ExplorePage(),
    FlowTab.library => const LibraryPage(),
    FlowTab.settings => const SettingsPage(),
  };

  FocusNode? _heldFocus;

  @override
  void didUpdateWidget(_TabHostPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (!widget.active) {
      final focus = FocusManager.instance.primaryFocus;
      final owner = focus?.context?.findAncestorStateOfType<_TabHostPageState>();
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
    return PageActivityScope(
      isActive: widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: ExcludeFocus(
          excluding: !widget.active,
          child: KeyboardInsetHold(
            child: BarredNavigator(
              key: widget.navigatorKey,
              barred: ViewScope.isMobileOf(context),
              observers: [_observer],
              pages: [
                RootPage(
                  child: _OverFloatingChrome(
                    tab: widget.tab,
                    child: PageFocusScope(child: _page),
                  ),
                ),
              ],
              onDidRemovePage: (_) {},
            ),
          ),
        ),
      ),
    );
  }
}

/// Continuously animates the bottom scroll clearance on `Springs.size` as
/// NavigationDock and PersistentMiniPlayerHost appear, hide, or change mode.
class _OverFloatingChrome extends ConsumerStatefulWidget {
  const _OverFloatingChrome({
    required this.tab,
    required this.child,
  });

  final FlowTab tab;
  final Widget child;

  @override
  ConsumerState<_OverFloatingChrome> createState() =>
      _OverFloatingChromeState();
}

class _OverFloatingChromeState extends ConsumerState<_OverFloatingChrome>
    with SingleTickerProviderStateMixin {
  late final SpringValue _inset = SpringValue(
    vsync: this,
    value: 0,
    spring: Springs.size,
    epsilon: 0.1,
  );

  bool _initialized = false;

  @override
  void dispose() {
    _inset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mobile = ViewScope.isMobileOf(context);
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.hasTrack),
    );
    final dockInset = mobile ? NavigationDock.insetOf(context) : 0.0;
    final playerExtra = hasTrack
        ? (mobile
              ? PersistentMiniPlayerHost.height + 10.0
              : PersistentMiniPlayerHost.height + 24.0)
        : 0.0;
    final target = dockInset + playerExtra;

    if (!_initialized ||
        !TickerMode.valuesOf(context).enabled ||
        MediaQuery.disableAnimationsOf(context)) {
      _initialized = true;
      _inset.jumpTo(target);
    } else {
      _inset.target = target;
    }

    return MediaQuery.removePadding(
      context: context,
      removeBottom: mobile || hasTrack,
      child: ValueListenableBuilder<double>(
        valueListenable: _inset,
        builder: (context, inset, child) =>
            BottomInsetScope(inset: math.max(0, inset), child: child!),
        child: widget.child,
      ),
    );
  }
}

class _TabStackObserver extends NavigatorObserver {
  _TabStackObserver(this.onChanged);

  final ValueChanged<bool> onChanged;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final stacked = topRoute.settings is! RootPage;
    if (stacked || previousTopRoute is! TransitionRoute) {
      onChanged(stacked);
      return;
    }
    unawaited(
      previousTopRoute.completed.whenComplete(() {
        if (topRoute.isCurrent) {
          onChanged(false);
        }
      }),
    );
  }
}
