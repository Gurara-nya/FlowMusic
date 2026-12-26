import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/settings/app_settings.dart';
import 'design_system/flow_theme.dart';
import 'features/shell/adaptive_shell.dart';

/// Enables both touch and mouse/trackpad drag scrolling on horizontal shelves
/// across Android, Windows, and macOS.
class FlowScrollBehavior extends MaterialScrollBehavior {
  const FlowScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class FlowMusicApp extends ConsumerWidget {
  const FlowMusicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(
      appSettingsProvider.select((s) => s.themeMode),
    );

    return MaterialApp(
      title: '流光音乐 · FlowMusic',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const FlowScrollBehavior(),
      themeMode: themeMode,
      theme: FlowTheme.buildTheme(Brightness.light),
      darkTheme: FlowTheme.buildTheme(Brightness.dark),
      home: const AdaptiveShell(),
    );
  }
}
