import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/app_settings.dart';

enum CollectionKind {
  playlist('歌单'),
  album('专辑');

  const CollectionKind(this.label);
  final String label;
}

/// A bookmark contains display metadata and a stable reference, never a
/// temporary playback URL. Reopening requests the current track list.
class SavedCollection {
  const SavedCollection({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    this.coverUrl,
  });
  final int id;
  final CollectionKind kind;
  final String title, subtitle;
  final String? coverUrl;
  String get key => '${kind.name}-$id';

  String encode() => jsonEncode({
    'kind': kind.name,
    'id': id,
    'title': title,
    'subtitle': subtitle,
    if (coverUrl != null) 'art': coverUrl,
  });

  static SavedCollection? decode(String json) {
    try {
      final x = jsonDecode(json) as Map<String, dynamic>;
      final id = x['id'] as int;
      final title = (x['title'] as String).trim();
      if (id <= 0 || title.isEmpty) return null;
      return SavedCollection(
        id: id,
        kind: CollectionKind.values.byName(x['kind'] as String),
        title: title,
        subtitle: x['subtitle'] as String? ?? '',
        coverUrl: x['art'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

final savedCollectionsProvider =
    NotifierProvider<SavedCollections, List<SavedCollection>>(
      SavedCollections.new,
    );

class SavedCollections extends Notifier<List<SavedCollection>> {
  static const _key = 'flow_saved_collections_v1';
  late SharedPreferences _prefs;
  late List<SavedCollection> _persisted;
  Future<void> _writes = Future.value();

  List<SavedCollection> _read() {
    final seen = <String>{};
    return List.unmodifiable([
      for (final row in _prefs.getStringList(_key) ?? const <String>[])
        if (SavedCollection.decode(row) case final item?
            when seen.add(item.key))
          item,
    ]);
  }

  @override
  List<SavedCollection> build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    return _persisted = _read();
  }

  /// UI responds to every tap immediately. Keep the same order on disk,
  /// including when a second tap arrives during a pending write.
  Future<bool> toggle(SavedCollection item) {
    final found = state.any((e) => e.key == item.key);
    final next = List<SavedCollection>.unmodifiable([
      if (!found) item,
      ...state.where((e) => e.key != item.key),
    ]);
    state = next;
    final done = _writes.then((_) async {
      var success = false;
      try {
        success = await _prefs.setStringList(_key, [
          for (final e in next) e.encode(),
        ]);
      } on Object {
        success = false;
      }
      if (success) {
        _persisted = next;
      } else if (ref.mounted && identical(state, next)) {
        state = _persisted;
      }
      return success;
    });
    _writes = done.then<void>((_) {});
    return done;
  }

  Future<void> reload() async {
    final pending = _writes;
    await pending;
    if (!ref.mounted || pending != _writes) return;
    await _prefs.reload();
    if (ref.mounted && pending == _writes) state = _persisted = _read();
  }
}
