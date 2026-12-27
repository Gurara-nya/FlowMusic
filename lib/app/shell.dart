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
import 'floating_controls.dart';
import 'navigation_motion.dart';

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

/// Single unbroken widget tree across Android Portrait, Android Landscape,
/// and Windows/macOS Desktop. Resizing the window or rotating the phone never
/// unmounts PageStage, scroll positions, or the persistent transport.
class FlowShell extends ConsumerStatefulWidget {
  const FlowShell({super.key});

  static final _navigators = {
    for (final tab in FlowTab.values) tab: GlobalKey<NavigatorState>(),
  };

  static Future<void> back(FlowTab tab) async =>
      _navigators[tab]!.currentState?.maybePop();

  static bool isStacked(FlowTab tab) =>
      _navigators[tab]!.currentState?.canPop() ?? false;

  @override
  ConsumerState<FlowShell> createState() => _FlowShellState();
}

class _FlowShellState extends ConsumerState<FlowShell> {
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
        FlowShell._navigators[tab]!.currentState?.popUntil(
          (route) => route.isFirst,
        );
      } else {
        ref.read(flowTabProvider.notifier).select(next);
      }
    }

    return PopGuard(
      onPop: (context) async {
        final navigator = FlowShell._navigators[tab]!.currentState;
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
                canExpand: width > _maxRailWidth,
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
                    pageBuilder: (context, index, active) => _TabHostPage(
                      tab: FlowTab.values[index],
                      active: active,
                      motion: _motions[FlowTab.values[index]]!,
                      navigatorKey:
                          FlowShell._navigators[FlowTab.values[index]]!,
                    ),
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
              ? () => ref
                    .read(appSettingsProvider.notifier)
                    .toggleSidebarExpanded()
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
              observers: [widget.motion, _heroes],
              pages: [RootPage(child: PageFocusScope(child: _page))],
              onDidRemovePage: (_) {},
            ),
          ),
        ),
      ),
    );
  }
}
