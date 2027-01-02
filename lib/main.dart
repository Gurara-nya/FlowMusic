import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'app/player_effects.dart';
import 'app/shell.dart';
import 'core/player/system_playback.dart';
import 'core/settings/app_settings.dart';
import 'core/update/update_controller.dart';
import 'features/platform/platform_hub_pages.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = SharedPreferences.getInstance();
  preparePlayerEffects();
  final prefs = await preferences;
  final root = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  if (args.contains('--ximalaya-login') ||
      args.contains('--ximalaya-subscriptions')) {
    root.read(flowTabProvider.notifier).select(FlowTab.ximalaya);
    root
        .read(ximalayaHubSectionProvider.notifier)
        .select(XimalayaHubSection.library);
  }
  startFlowMusic(root);
  unawaited(_checkAfterLaunch(root));
}

void startFlowMusic(
  ProviderContainer root, {
  Future<void> Function(ProviderContainer) connect = initializeSystemPlayback,
}) {
  runApp(
    UncontrolledProviderScope(container: root, child: const FlowMusicApp()),
  );
  // An Android media-button launch can have no visible frame. Connect in
  // parallel, not in a post-frame callback. The session reads current state
  // when it binds, including actions taken while binding was in flight.
  unawaited(connect(root));
}

Future<void> _checkAfterLaunch(ProviderContainer root) async {
  final binding = WidgetsBinding.instance;
  await binding.waitUntilFirstFrameRasterized;
  await Future<void>.delayed(const Duration(seconds: 3));
  if (binding.lifecycleState == AppLifecycleState.resumed) {
    await root.read(appUpdateProvider.notifier).check(silent: true);
  }
}
