import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/app_settings.dart';
import 'ximalaya_site.dart';

class ShelfItem {
  const ShelfItem(this.page, this.title, {this.saved = false});

  final SpokenRef page;
  final String title;
  final bool saved;

  String encode() => jsonEncode({
    'id': page.id,
    'type': page.kind.name,
    'title': title,
    'saved': saved,
  });

  static ShelfItem? decode(String input) {
    try {
      final data = jsonDecode(input) as Map;
      final ref = SpokenRef(
        SpokenKind.values.byName(data['type'] as String),
        data['id'] as int,
      );
      if (XmSite.reference(ref.url) != ref) return null;
      return ShelfItem(
        ref,
        _title(ref, data['title'] as String),
        saved: data['saved'] == true,
      );
    } on Object {
      return null;
    }
  }

  static String _title(SpokenRef page, String value) {
    final title = value
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'\s*[-_｜|]\s*喜马拉雅.*$'), '')
        .replaceFirst(RegExp(r'_[^_]+_[^_]+_.*$'), '');
    return title.isEmpty || title.contains('://') || title.contains('喜马拉雅登录')
        ? '${page.kind.label} ${page.id}'
        : String.fromCharCodes(title.runes.take(100));
  }
}

final spokenShelfProvider = NotifierProvider<SpokenShelf, List<ShelfItem>>(
  SpokenShelf.new,
);

/// A small local reading list. A visit never implies subscription or playback.
class SpokenShelf extends Notifier<List<ShelfItem>> {
  static const _key = 'flow_spoken_shelf_v1';
  Future<void> _writes = Future.value();
  @override
  List<ShelfItem> build() {
    final rows =
        ref.watch(sharedPreferencesProvider).getStringList(_key) ?? const [];
    final seen = <SpokenRef>{};
    return List.unmodifiable([
      for (final row in rows)
        if (ShelfItem.decode(row) case final item? when seen.add(item.page))
          item,
    ]);
  }

  Future<bool> visit(SpokenRef page, String title, {bool toggle = false}) {
    if (XmSite.reference(page.url) != page) return Future.value(false);
    final old = state.where((e) => e.page == page).firstOrNull;
    final label = title.trim().isEmpty && old != null
        ? old.title
        : ShelfItem._title(page, title);
    if (!toggle && old != null && old == state.first && old.title == label) {
      return Future.value(true);
    }
    final saved = old?.saved ?? false;
    final item = ShelfItem(page, label, saved: toggle ? !saved : saved);
    var recent = item.saved ? 0 : 1;
    return _commit([
      item,
      for (final entry in state)
        if (entry.page != page && (entry.saved || ++recent <= 40)) entry,
    ]);
  }

  Future<void> reload() async {
    final pending = _writes;
    await pending;
    if (!ref.mounted || pending != _writes) return;
    await ref.read(sharedPreferencesProvider).reload();
    if (ref.mounted && pending == _writes) ref.invalidateSelf();
  }

  Future<bool> clearVisits() => _commit(state.where((e) => e.saved).toList());

  Future<bool> _commit(List<ShelfItem> entries) {
    final prefs = ref.read(sharedPreferencesProvider);
    final next = List<ShelfItem>.unmodifiable(entries);
    state = next;
    final done = _writes.then((_) async {
      try {
        if (await prefs.setStringList(_key, [
          for (final e in next) e.encode(),
        ])) {
          return true;
        }
      } on Object {
        // The last persisted shelf can still be read.
      }
      if (ref.mounted && identical(next, state)) {
        await prefs.reload();
        if (ref.mounted && identical(next, state)) ref.invalidateSelf();
      }
      return false;
    });
    _writes = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }
}
