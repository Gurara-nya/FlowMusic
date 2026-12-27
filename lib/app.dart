import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/shell.dart';
import 'app/theme.dart';
import 'app/ui_strings.dart';
import 'core/player/player_controller.dart';
import 'core/settings/app_settings.dart';
import 'core/spoken/source.dart';
import 'core/spoken/ximalaya_site.dart';
import 'design_system/cover_source.dart';
import 'features/spoken/spoken_layer.dart';
import 'ui/ui.dart';

class FlowMusicApp extends ConsumerStatefulWidget {
  const FlowMusicApp({super.key});

  @override
  ConsumerState<FlowMusicApp> createState() => _FlowMusicAppState();
}

class _FlowMusicAppState extends ConsumerState<FlowMusicApp>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Clear optical lens glass at 0.0, frosted ground glass at 1.0.
  late final SpringValue _frost;

  static double _frostOf(GlassLook glass) => glass == GlassLook.frosted ? 1 : 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SystemNavigator.setFrameworkHandlesBack(true));
    if (defaultTargetPlatform == TargetPlatform.android) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _frost = SpringValue(
      vsync: this,
      value: _frostOf(ref.read(appSettingsProvider).glassLook),
      spring: Springs.layout,
    );
    ref.listenManual(appSettingsProvider.select((s) => s.glassLook), (
      previous,
      glass,
    ) {
      if (glass == GlassLook.opaque) return;
      if (previous == GlassLook.opaque ||
          WidgetsBinding
              .instance
              .platformDispatcher
              .accessibilityFeatures
              .disableAnimations) {
        _frost.jumpTo(_frostOf(glass));
      } else {
        _frost.target = _frostOf(glass);
      }
    });
  }

  @override
  void didHaveMemoryPressure() => CoverSource.shared.clear();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _frost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (themeMode, textScale, glass) = ref.watch(
      appSettingsProvider.select(
        (s) => (s.themeMode, s.textScale, s.glassLook),
      ),
    );

    final isDesktop =
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux;

    return PrismApp(
      title: '流光音乐 · FlowMusic',
      navigatorKey: rootNavigatorKey,
      debugShowCheckedModeBanner: false,
      onNavigationNotification: (_) => true,
      themeMode: themeMode,
      theme: watchFlowTheme(ref, Brightness.light),
      darkTheme: watchFlowTheme(ref, Brightness.dark),
      locale: appLocale,
      supportedLocales: const [appLocale],
      localizationsDelegates: const [
        FlowUiStrings.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      liquidGlass: glass == GlassLook.opaque ? null : LiquidGlassQuality.ultra,
      liquidGlassFrost: _frost,
      localGlassContrast: true,
      textScale: textScale,
      minTextScale: 0.85,
      maxTextScale: 1.35,
      stackedBanners: isDesktop,
      bannerTopInset: bannerBarClearance,
      onGenerateRoute: (settings) => HomeRoute(
        settings: settings,
        builder: (_) => const SpokenLayer(child: FlowShell()),
      ),
      builder: (context, child) => _SystemBars(
        child: PageFrame(
          child: ListLeadingStyle(
            toneOf: glyphToneOf,
            child: _FlowKeyboardAndMouseAmbient(
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.child});

  static const double _maxMobileWidth = 600.0;

  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: LayoutBuilder(
      builder: (context, constraints) => ViewScope(
        size: constraints.biggest,
        listInsets: ListInsets(
          margin: FlowGeometry.margin(constraints.maxWidth),
          leading: FlowGeometry.edge,
        ),
        // On a short landscape phone a bottom dock and the mini player
        // could otherwise consume almost all of the space below the title.
        isMobile:
            constraints.maxWidth <= _maxMobileWidth &&
            !(constraints.maxWidth >= 480 &&
                constraints.maxHeight < 420 &&
                constraints.maxWidth > constraints.maxHeight * 1.14),
        child: child,
      ),
    ),
  );
}

class _SystemBars extends StatelessWidget {
  const _SystemBars({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return child;
    }
    final ink = Theme.of(context).brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    final gestures = MediaQuery.systemGestureInsetsOf(context);
    final hasButtons = gestures.left == 0 && gestures.right == 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      sized: false,
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: ink,
        systemNavigationBarIconBrightness: ink,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
      child: SystemButtons(
        height: hasButtons ? MediaQuery.paddingOf(context).bottom : 0,
        child: child,
      ),
    );
  }
}

/// Global keyboard shortcuts (`Ctrl/Cmd+1..4` tab switch, `Space` play/pause,
/// `Escape` / `Alt+Left` / Mouse Back button navigation).
class _FlowKeyboardAndMouseAmbient extends ConsumerStatefulWidget {
  const _FlowKeyboardAndMouseAmbient({required this.child});

  final Widget child;

  @override
  ConsumerState<_FlowKeyboardAndMouseAmbient> createState() =>
      _FlowKeyboardAndMouseAmbientState();
}

class _FlowKeyboardAndMouseAmbientState
    extends ConsumerState<_FlowKeyboardAndMouseAmbient> {
  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
  ];

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool get _rootCovered => rootNavigatorKey.currentState?.canPop() ?? false;

  void _back() {
    if (_rootCovered) {
      unawaited(rootNavigatorKey.currentState?.maybePop());
    } else if (ref.read(spokenWindowProvider).visible) {
      unawaited(ref.read(spokenWindowProvider.notifier).back());
    } else {
      unawaited(
        FlowShell.back(ref.read(flowTabProvider), ref.read(flowSourceProvider)),
      );
    }
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!_rootCovered && ref.read(spokenWindowProvider).visible) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        ref.read(spokenWindowProvider.notifier).hide();
        return true;
      }
      // Typing and keyboard controls stay with the official player.
      return false;
    }
    final focus = FocusManager.instance.primaryFocus;
    final isTyping =
        focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

    if (!isTyping && event.logicalKey == LogicalKeyboardKey.space) {
      final player = ref.read(playerControllerProvider);
      if (player.hasTrack) {
        unawaited(
          ref.read(playerControllerProvider.notifier).togglePlayPause(),
        );
        return true;
      }
    }

    final keys = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final main = mac ? keys.isMetaPressed : keys.isControlPressed;
    if (main && !keys.isShiftPressed && !keys.isAltPressed && !_rootCovered) {
      final idx = _digits.indexOf(event.logicalKey);
      if (idx >= 0 && idx < FlowTab.values.length) {
        ref.read(flowTabProvider.notifier).select(FlowTab.values[idx]);
        return true;
      }
    }

    if (!isTyping &&
        (mac
            ? main && event.logicalKey == LogicalKeyboardKey.bracketLeft
            : keys.isAltPressed &&
                  !main &&
                  event.logicalKey == LogicalKeyboardKey.arrowLeft)) {
      _back();
      return true;
    }

    if (!isTyping && event.logicalKey == LogicalKeyboardKey.escape) {
      if (_rootCovered) {
        unawaited(rootNavigatorKey.currentState?.maybePop());
        return true;
      }
      final tab = ref.read(flowTabProvider);
      if (FlowShell.isStacked(tab, ref.read(flowSourceProvider))) {
        unawaited(FlowShell.back(tab, ref.read(flowSourceProvider)));
        return true;
      }
    }

    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.buttons & kBackMouseButton != 0) {
          _back();
        }
      },
      child: widget.child,
    );
  }
}
