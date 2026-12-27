import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';

/// Browsing source, independent from the currently audible player.
enum FlowSource { music, spoken }

final flowSourceProvider = NotifierProvider<FlowSourceChoice, FlowSource>(
  FlowSourceChoice.new,
);

class FlowSourceChoice extends Notifier<FlowSource> {
  static const _key = 'flow_browse_source';
  @override
  FlowSource build() =>
      ref.watch(sharedPreferencesProvider).getString(_key) ==
          FlowSource.spoken.name
      ? FlowSource.spoken
      : FlowSource.music;

  Future<void> select(FlowSource value) async {
    if (state == value) return;
    state = value;
    await ref.read(sharedPreferencesProvider).setString(_key, value.name);
  }
}
