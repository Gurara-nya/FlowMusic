import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'catalog.dart';
import 'site_reader.dart';
import 'ximalaya_site.dart';

final spokenTransportProvider = Provider<SpokenTransport>((ref) {
  final session = SpokenTransport();
  ref.onDispose(session.dispose);
  return session;
});

typedef SiteCommand = Future<Map?> Function(
  SiteAction op, {
  SpokenRef? episode,
  int? seconds,
});

class SpokenMedia {
  const SpokenMedia({
    required this.title,
    this.episode,
    this.cover,
    required this.playing,
    required this.seekable,
    required this.duration,
    required this.position,
    this.hasPrevious = false,
    this.hasNext = false,
  });
  final String title;
  final SpokenRef? episode;
  final String? cover;
  final bool playing, seekable, hasPrevious, hasNext;
  final Duration position, duration;

  static SpokenMedia? decode(Map? input) {
    if (input == null || input['ready'] != true) return null;
    final title = cleanLabel(input['title']);
    final total = input['duration'];
    final head = input['position'];
    if (title.isEmpty ||
        total is! int ||
        total < 0 ||
        total > 360000000 ||
        head is! int ||
        head < 0 ||
        head > 360000000) {
      return null;
    }
    final id = parseSpokenKey(input['key']);
    return SpokenMedia(
      title: title,
      episode: id?.kind == SpokenKind.episode ? id : null,
      cover: spokenArt(input['image']),
      playing: input['playing'] == true,
      seekable: total > 0 && input['seek'] == true,
      position: Duration(milliseconds: total > 0 ? head.clamp(0, total) : head),
      duration: Duration(milliseconds: total),
      hasPrevious: input['previous'] == true,
      hasNext: input['next'] == true,
    );
  }
}

/// Synchronises only with the official player's reported state, including
/// when controls in the official view, system buttons or timers change it.
class SpokenTransport extends ChangeNotifier {
  SpokenMedia? _media;
  SpokenMedia? get media => _media;
  SiteCommand? _send;
  Timer? _poll;
  int _generation = 0;
  int _command = 0;
  bool _visible = true;
  int _misses = 0;
  int _samePosition = 0;
  bool _waiting = false;
  bool get waiting => _waiting;
  bool _siteRequested = false;
  bool _busy = false;
  bool get busy => _busy;
  bool _disposed = false;
  VoidCallback? onRequiresWebsite;
  void attach(SiteCommand callback, {required VoidCallback showSite}) {
    _send = callback;
    onRequiresWebsite = showSite;
    start();
  }

  void start() {
    _generation++;
    _poll?.cancel();
    if (_send != null) _schedule(const Duration(milliseconds: 180));
  }

  void detach() {
    final changed = _media != null;
    _poll?.cancel();
    _generation++;
    _command++;
    _busy = false;
    _send = null;
    _media = null;
    _waiting = false;
    _samePosition = 0;
    _siteRequested = false;
    _misses = 0;
    onRequiresWebsite = null;
    if (changed && !_disposed) {
      scheduleMicrotask(() {
        if (!_disposed && _media == null) notifyListeners();
      });
    }
  }

  void setVisible(bool value) {
    _visible = value;
    if (value) start();
  }

  void _schedule(Duration duration) {
    _poll?.cancel();
    if (_send == null || _disposed) return;
    _poll = Timer(duration, _read);
  }

  Future<void> _read() async {
    final token = _generation;
    final op = _send;
    if (op == null || _disposed) return;
    Map? result;
    try {
      result = await op(SiteAction.status);
    } catch (_) {}
    if (_disposed || token != _generation) return;
    final fresh = SpokenMedia.decode(result);
    if (result?['guarded'] == true) {
      if (!_siteRequested) onRequiresWebsite?.call();
      _siteRequested = true;
      _waiting = false;
      if (_media != null) {
        _media = null;
        notifyListeners();
      }
      _schedule(const Duration(milliseconds: 1700));
      return;
    }
    if (fresh != null) {
      _misses = 0;
      final was = _media;
      final stalled =
          fresh.playing &&
          was?.playing == true &&
          was?.title == fresh.title &&
          was?.position == fresh.position;
      _samePosition = stalled ? _samePosition + 1 : 0;
      final waitingBefore = _waiting;
      _waiting =
          fresh.playing &&
          (_samePosition >= (_visible ? 7 : 4) ||
              (fresh.position == Duration.zero &&
                  (was == null || was.title != fresh.title || _waiting)));
      if (!stalled || !fresh.playing) _siteRequested = false;
      if (!_siteRequested && _samePosition >= (_visible ? 19 : 9)) {
        _siteRequested = true;
        onRequiresWebsite?.call();
      }
      _media = fresh;
      if (was == null ||
          waitingBefore != _waiting ||
          fresh.playing != was.playing ||
          fresh.title != was.title ||
          fresh.position != was.position ||
          fresh.duration != was.duration ||
          fresh.cover != was.cover ||
          fresh.episode != was.episode ||
          fresh.seekable != was.seekable ||
          fresh.hasNext != was.hasNext ||
          fresh.hasPrevious != was.hasPrevious) {
        notifyListeners();
      }
    } else if (_media != null && ++_misses >= 2) {
      _waiting = false;
      _media = null;
      notifyListeners();
    }
    _schedule(
      Duration(
        milliseconds: _media?.playing == true
            ? (_visible ? 360 : 870)
            : (_visible ? 1950 : 4000),
      ),
    );
  }

  Future<bool> invoke(
    SiteAction action, {
    SpokenRef? episode,
    int? seconds,
  }) async {
    final send = _send;
    if (send == null || _busy || _disposed) return false;
    final ticket = ++_command;
    _busy = true;
    notifyListeners();
    var ok = false;
    try {
      final result = await send(action, episode: episode, seconds: seconds);
      ok = result?['ok'] == true;
    } catch (_) {
      ok = false;
    }
    if (_disposed || ticket != _command) return false;
    _busy = false;
    notifyListeners();
    if (!ok) {
      onRequiresWebsite?.call();
      return false;
    }
    start();
    return true;
  }

  Future<bool> toggle() =>
      invoke(media?.playing == true ? SiteAction.pause : SiteAction.play);
  Future<bool> seek(int seconds) async {
    final item = _media;
    if (item == null || !item.seekable) return false;
    return invoke(
      SiteAction.seek,
      seconds: seconds.clamp(0, item.duration.inSeconds),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    detach();
    super.dispose();
  }
}
