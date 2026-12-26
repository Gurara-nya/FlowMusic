import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/cover_flow_view.dart';
import '../../design_system/flow_theme.dart';
import '../detail/collection_detail_page.dart';
import '../explore/explore_page.dart';
import '../home/home_page.dart';
import '../library/library_page.dart';
import '../settings/settings_page.dart';
import 'glass_chrome.dart';

/// Adaptive Multi-Platform Shell:
/// 1. Android Portrait (`< 780dp`, portrait):
///    - Floating Liquid Glass draggable-pill bottom tab bar + Floating Mini-Player capsule
/// 2. Android Landscape (`< 900dp` or compact height `< 520dp`, `width > height`):
///    - Landscape 3-capsule bottom chrome bar + automatic / 1-tap 3D Cover Flow with glossy floor reflection
/// 3. Windows / macOS Wide Desktop (`>= 780dp` and `height >= 500dp`):
///    - Left translucent Glass Sidebar + Main Canvas + Floating bottom capsule Desktop Player Bar
class AdaptiveShell extends ConsumerStatefulWidget {
  const AdaptiveShell({super.key});

  @override
  ConsumerState<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends ConsumerState<AdaptiveShell> {
  FlowNavTab _selectedTab = FlowNavTab.home;
  bool? _manualCoverFlowOverride;
  bool _wasMobileLandscape = false;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final playback = ref.watch(playerControllerProvider);
    final autoLandscapeCf = ref.watch(
      appSettingsProvider.select((s) => s.autoLandscapeCoverFlow),
    );

    final isMobileLandscape =
        size.width > size.height &&
        (size.height < 520 || size.width < FlowTheme.compactBreakpoint);
    final isWideDesktop =
        !isMobileLandscape && size.width >= FlowTheme.compactBreakpoint;

    // Reset manual override when device orientation flips between portrait & landscape
    if (isMobileLandscape != _wasMobileLandscape) {
      _wasMobileLandscape = isMobileLandscape;
      _manualCoverFlowOverride = null;
    }

    final coverFlowActive =
        _manualCoverFlowOverride ??
        (isMobileLandscape &&
            autoLandscapeCf &&
            (_selectedTab == FlowNavTab.library ||
                _selectedTab == FlowNavTab.home));

    if (isWideDesktop) {
      final bottomClearance = playback.hasTrack ? 96.0 : 28.0;
      return Scaffold(
        body: Stack(
          children: [
            Row(
              children: [
                DesktopGlassSidebar(
                  selectedTab: _selectedTab,
                  onSelectTab: (tab) {
                    setState(() {
                      _selectedTab = tab;
                      _manualCoverFlowOverride = false;
                    });
                  },
                ),
                Expanded(
                  child: SafeArea(
                    left: false,
                    child: _buildActiveTabBody(
                      bottomClearance: bottomClearance,
                      coverFlowActive: _manualCoverFlowOverride ?? false,
                    ),
                  ),
                ),
              ],
            ),
            if (playback.hasTrack)
              Positioned(
                left: FlowTheme.desktopSidebarWidth + 16,
                right: 20,
                bottom: 12,
                child: const DesktopFloatingPlayerBar(),
              ),
          ],
        ),
      );
    }

    if (isMobileLandscape) {
      const bottomClearance =
          FlowTheme.landscapeBarHeight + 22;
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
              bottom: false,
              child: coverFlowActive && _selectedTab == FlowNavTab.home
                  ? _buildHomeLandscapeCoverFlow(bottomClearance)
                  : _buildActiveTabBody(
                      bottomClearance: bottomClearance,
                      coverFlowActive: coverFlowActive,
                    ),
            ),
            SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: LandscapeThreeCapsuleBar(
                    selectedTab: _selectedTab,
                    onSelectTab: (tab) => setState(() => _selectedTab = tab),
                    coverFlowActive: coverFlowActive,
                    onToggleCoverFlow: () {
                      setState(() {
                        _manualCoverFlowOverride = !coverFlowActive;
                      });
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Android / Compact Portrait Layout
    final bottomClearance = FlowTheme.mobileBottomClearance(
      hasTrack: playback.hasTrack,
    );

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            bottom: false,
            child: _buildActiveTabBody(
              bottomClearance: bottomClearance,
              coverFlowActive: _manualCoverFlowOverride ?? false,
            ),
          ),
          SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  FlowTheme.mobileChromeHorizontalMargin,
                  0,
                  FlowTheme.mobileChromeHorizontalMargin,
                  FlowTheme.mobileChromeBottomGap,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (playback.hasTrack) ...[
                      const FloatingMiniPlayerCapsule(),
                      const SizedBox(height: FlowTheme.mobileChromeGap),
                    ],
                    GlassBottomTabBar(
                      selectedTab: _selectedTab,
                      onSelect: (tab) {
                        setState(() {
                          _selectedTab = tab;
                          _manualCoverFlowOverride = false;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTabBody({
    required double bottomClearance,
    required bool coverFlowActive,
  }) {
    return AnimatedSwitcher(
      duration: FlowTheme.standardDuration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: switch (_selectedTab) {
        FlowNavTab.home => HomePage(
          key: const ValueKey('tab_home'),
          bottomClearance: bottomClearance,
        ),
        FlowNavTab.explore => ExplorePage(
          key: const ValueKey('tab_explore'),
          bottomClearance: bottomClearance,
        ),
        FlowNavTab.library => LibraryPage(
          key: ValueKey('tab_library_$coverFlowActive'),
          bottomClearance: bottomClearance,
          forceCoverFlow: coverFlowActive,
          onToggleCoverFlow: () {
            setState(() {
              _manualCoverFlowOverride = !coverFlowActive;
            });
          },
        ),
        FlowNavTab.settings => SettingsPage(
          key: const ValueKey('tab_settings'),
          bottomClearance: bottomClearance,
        ),
      },
    );
  }

  Widget _buildHomeLandscapeCoverFlow(double bottomClearance) {
    final bundle = ref.watch(homeDiscoveryProvider).value;
    final playlists = bundle?.recommendedPlaylists ?? const [];
    return CoverFlowView(
      items: [
        for (final p in playlists)
          CoverFlowItemData(
            id: '${p.id}',
            title: p.name,
            subtitle: p.subtitle,
            coverUrl: p.resizedCover(512),
          ),
      ],
      bottomInset: bottomClearance,
      onOpen: (item) {
        final pid = int.tryParse(item.id);
        final matched = playlists.where((p) => p.id == pid).firstOrNull;
        if (matched != null) {
          CollectionDetailPage.openPlaylist(context, matched);
        }
      },
      onPlay: (item) async {
        final pid = int.tryParse(item.id);
        if (pid == null) return;
        final detail = await ref
            .read(neteaseClientProvider)
            .fetchPlaylistDetail(pid);
        await ref
            .read(playerControllerProvider.notifier)
            .playQueue(detail.tracks);
      },
    );
  }
}
