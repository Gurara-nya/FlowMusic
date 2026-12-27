import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'app/player_effects.dart';
import 'core/player/system_playback.dart';
import 'core/settings/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = SharedPreferences.getInstance();
  preparePlayerEffects();
  final prefs = await preferences;
  startFlowMusic(
    ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    ),
  );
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
