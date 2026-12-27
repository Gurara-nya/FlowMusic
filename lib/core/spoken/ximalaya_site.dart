import 'package:flutter_riverpod/flutter_riverpod.dart';

enum SpokenKind {
  episode('sound', '单集'),
  album('album', '专辑');

  const SpokenKind(this.path, this.label);
  final String path;
  final String label;
}

/// Strictly a reference to a public page. Never store a full navigation URL.
class SpokenRef {
  const SpokenRef(this.kind, this.id);
  final SpokenKind kind;
  final int id;
  String get key => '${kind.path}/$id';
  Uri get url => Uri.https('www.ximalaya.com', '/$key');

  @override
  bool operator ==(Object other) =>
      other is SpokenRef && kind == other.kind && id == other.id;
  @override
  int get hashCode => Object.hash(kind, id);
}

abstract final class XmSite {
  static final home = Uri.https('www.ximalaya.com', '/');
  static final subscriptions = Uri.https('www.ximalaya.com', '/my/subscribed');
  static final login = Uri.https('passport.ximalaya.com', '/page/web/login', {
    'fromUri': subscriptions.toString(),
  });
  static Uri search(String text) {
    final term = text.trim();
    if (term.isEmpty || term == '.' || term == '..') return home;
    return Uri(
      scheme: 'https',
      host: home.host,
      pathSegments: ['search', term],
    );
  }

  static bool canChangeLayout(Uri uri) =>
      playbackPage(uri) &&
      (uri.path == '/' ||
          (uri.pathSegments.firstOrNull == 'search' &&
              uri.pathSegments.length == 2) ||
          reference(uri) != null);

  static Uri forLayout(Uri request, {required bool mobile}) {
    if (!canChangeLayout(request)) return request;
    final page = reference(request)?.url ?? request;
    return page.replace(host: mobile ? 'm.ximalaya.com' : 'www.ximalaya.com');
  }

  static bool allows(Uri url) =>
      url.scheme == 'https' &&
      url.port == 443 &&
      url.userInfo.isEmpty &&
      const {
        'www.ximalaya.com',
        'm.ximalaya.com',
        'passport.ximalaya.com',
      }.contains(url.host);

  static bool playbackPage(Uri url) {
    if (!allows(url) || url.host == login.host) return false;
    final first = url.pathSegments.firstOrNull?.toLowerCase();
    return !const {
      'login',
      'passport',
      'register',
      'oauth',
      'auth',
      'payment',
      'pay',
      'account',
    }.contains(first);
  }

  static SpokenRef? reference(Uri uri) {
    if (!playbackPage(uri)) return null;
    final parts = uri.pathSegments.where((e) => e.isNotEmpty).toList();
    if (parts.length != 2 ||
        !RegExp(r'^[1-9][0-9]{0,14}$').hasMatch(parts.last)) {
      return null;
    }
    final kind = SpokenKind.values
        .where((k) => k.path == parts.first)
        .firstOrNull;
    if (kind == null) return null;
    return SpokenRef(kind, int.parse(parts.last));
  }
}

class SpokenWindowState {
  const SpokenWindowState({
    this.request,
    this.revision = 0,
    this.visible = false,
  });
  final Uri? request;
  final int revision;
  final bool visible;
  bool get created => request != null;
}

final spokenWindowProvider = NotifierProvider<SpokenWindow, SpokenWindowState>(
  SpokenWindow.new,
);

/// A single browsing session outlives tab switches and the expanded player.
/// Changing visibility alone must never reload the page or rotate a login QR.
class SpokenWindow extends Notifier<SpokenWindowState> {
  @override
  SpokenWindowState build() => const SpokenWindowState();

  Future<bool> Function()? navigateBack;

  Future<void> back() async {
    final before = state;
    if (!before.visible) return;
    if (await navigateBack?.call() == true) return;
    if (ref.mounted && identical(before, state)) hide();
  }

  void open(Uri url) {
    if (!XmSite.allows(url)) return;
    state = SpokenWindowState(
      request: url,
      revision: state.revision + 1,
      visible: true,
    );
  }

  void hide() {
    if (!state.visible) return;
    state = SpokenWindowState(request: state.request, revision: state.revision);
  }

  void show() {
    if (!state.created) return open(XmSite.home);
    state = SpokenWindowState(
      request: state.request,
      revision: state.revision,
      visible: true,
    );
  }

  void close() {
    state = SpokenWindowState(revision: state.revision + 1);
  }
}
