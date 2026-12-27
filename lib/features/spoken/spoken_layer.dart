import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/messages.dart';
import '../../core/player/player_controller.dart';
import '../../core/spoken/catalog.dart';
import '../../core/spoken/session.dart';
import '../../core/spoken/site_reader.dart';
import '../../core/spoken/transport.dart';
import '../../core/spoken/spoken_shelf.dart';
import '../../core/spoken/ximalaya_site.dart';
import '../../ui/ui.dart';
import 'catalog_panel.dart';
import 'official_view.dart';
import 'transport_bar.dart';

/// The web runtime is constructed on first use. Minimising keeps the actual
/// browser alive. Starting a music track releases the web player entirely.
class SpokenLayer extends ConsumerWidget {
  const SpokenLayer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(spokenWindowProvider);
    ref.listen(spokenWindowProvider.select((w) => w.visible), (old, shown) {
      if (shown && ref.read(playerControllerProvider).playWhenReady) {
        unawaited(ref.read(playerControllerProvider.notifier).pause());
      }
    });
    ref.listen(playerControllerProvider.select((s) => s.playWhenReady), (
      old,
      play,
    ) {
      if (play && ref.read(spokenWindowProvider).created) {
        ref.read(spokenWindowProvider.notifier).close();
      }
    });
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: window.visible,
          child: ExcludeFocus(
            excluding: window.visible,
            child: IgnorePointer(
              ignoring: window.visible,
              child: TickerMode(enabled: !window.visible, child: child),
            ),
          ),
        ),
        SpringBuilder(
          value: window.visible ? 1 : 0,
          spring: Springs.layout,
          child: window.created
              ? _BrowserPage(window: window)
              : const SizedBox.shrink(),
          builder: (context, value, child) {
            final t = value.clamp(0.0, 1.0);
            return Offstage(
              offstage: t == 0,
              child: ExcludeFocus(
                excluding: !window.visible,
                child: IgnorePointer(
                  ignoring: !window.visible,
                  child: Transform.translate(
                    offset: Offset(0, (1 - t) * 32),
                    child: Fade.content(opacity: t, child: child!),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _BrowserPage extends ConsumerStatefulWidget {
  const _BrowserPage({required this.window});
  final SpokenWindowState window;
  @override
  ConsumerState<_BrowserPage> createState() => _BrowserPageState();
}

typedef _SiteSlot = ({
  GlobalKey<OfficialViewState> view,
  Uri request,
  bool mobile,
  int revision,
  Uri? current,
  SpokenCatalog? catalog,
  SpokenRef? page,
  String title,
});

class _BrowserPageState extends ConsumerState<_BrowserPage> {
  GlobalKey<OfficialViewState> _view = GlobalKey();
  final _scaffold = GlobalKey<ScaffoldState>();
  late final SpokenWindow _portal;
  late String _host;
  bool _loading = true;
  bool _failed = false;
  String _query = '';
  bool _mobile = false;
  Uri? _layoutTarget;
  Uri get _request => XmSite.forLayout(
    _layoutTarget ?? widget.window.request!,
    mobile: _mobile,
  );
  SpokenRef? _page;
  String _title = '';
  Timer? _timeout;

  late final SpokenTransport _transport;
  late final SpokenAccount _account;
  Timer? _wake;
  Timer? _directCheck;
  bool _watchingSite = false;

  // A direct play on the official screen also takes audio ownership. No
  // background polling is necessary for the browser when our UI covers it.
  void _monitorSite() {
    _directCheck?.cancel();
    if (!mounted ||
        _listening == null ||
        _native ||
        _checkingPage ||
        !widget.window.visible ||
        _current == null ||
        !canReadCatalog(_current!)) {
      return;
    }
    _directCheck = Timer(const Duration(milliseconds: 710), () async {
      if (!mounted || _watchingSite || _listening == null || _native) return;
      _watchingSite = true;
      final token = _visit;
      try {
        final value = await _view.currentState?.query(SiteAction.status);
        if (mounted &&
            token == _visit &&
            _listening != null &&
            !_native &&
            SpokenMedia.decode(value)?.playing == true) {
          await _takeOver();
        }
      } finally {
        _watchingSite = false;
        if (mounted) _monitorSite();
      }
    });
  }

  int _visit = 0;
  Uri? _current;
  SpokenCatalog? _catalog;
  bool _checkingPage = false;
  bool _official = false;
  bool _forceSite = false;
  bool _awaitingSubscriptions = false;
  bool get _native => _catalog != null && !_official && !_forceSite && !_failed;
  // At most two live documents. A navigation from a playing document
  // keeps its owner mounted, with all subsequent browsing in the other slot.
  _SiteSlot? _listening;
  int? _restoredRevision;
  bool _taking = false;
  _SiteSlot get _front => (
    view: _view,
    request: _request,
    mobile: _mobile,
    revision: _restoredRevision ?? widget.window.revision,
    current: _current,
    catalog: _catalog,
    page: _page,
    title: _title,
  );

  void _keepPlaying(SpokenWindowState previous) {
    if (_listening != null ||
        _transport.media?.playing != true ||
        _view.currentState == null ||
        _current == null ||
        !canReadCatalog(_current!)) {
      return;
    }
    _listening = (
      view: _view,
      request: XmSite.forLayout(
        _layoutTarget ?? previous.request!,
        mobile: _mobile,
      ),
      mobile: _mobile,
      revision: _restoredRevision ?? previous.revision,
      current: _current,
      catalog: _catalog,
      page: _page,
      title: _title,
    );
    _view = GlobalKey();
    _current = null;
  }

  bool _returnToAudio() {
    final saved = _listening;
    if (saved == null || !mounted) return false;
    _wake?.cancel();
    _timeout?.cancel();
    _visit++;
    setState(() {
      _listening = null;
      _view = saved.view;
      _layoutTarget = saved.request;
      _mobile = saved.mobile;
      _restoredRevision = saved.revision;
      _current = saved.current;
      _page = saved.page;
      _title = saved.title;
      _host = saved.current?.host ?? saved.request.host;
      _catalog = saved.catalog;
      _checkingPage = false;
      _failed = false;
      _loading = false;
      _forceSite = false;
      _official = saved.catalog == null;
    });
    return true;
  }

  void _needsOfficialPlayer() {
    if (!mounted || _taking) return;
    _returnToAudio();
    _showWebsite();
  }

  Future<bool> _takeOver() async {
    if (_listening == null) return true;
    if (_taking) return false;
    _taking = true;
    final before = _visit;
    try {
      if (_transport.media?.playing == true) {
        await _transport.invoke(SiteAction.pause);
      }
      if (!mounted || _visit != before) return false;
      final current = _view.currentState;
      if (current == null) return false;
      _transport.detach();
      setState(() => _listening = null);
      _transport.attach(current.query, showSite: _needsOfficialPlayer);
      return true;
    } finally {
      _taking = false;
    }
  }

  Widget _slot(_SiteSlot slot, {required bool background}) {
    bool front() => mounted && slot.view == _view;
    final covered = background || _native || _checkingPage;
    return Offstage(
      key: ValueKey(slot.view),
      offstage: background,
      child: ExcludeSemantics(
        excluding: covered,
        child: ExcludeFocus(
          excluding: covered,
          child: IgnorePointer(
            ignoring: covered,
            child: OfficialView(
              key: slot.view,
              request: slot.request,
              mobile: slot.mobile,
              revision: slot.revision,
              onPage: (uri, finished) {
                if (front()) _onPage(uri, finished);
              },
              onFailure: () {
                if (front()) _fail();
              },
              onBlocked: () {
                if (front()) showFlowBanner('请在喜马拉雅官网内使用此功能');
              },
              onLocation: (host) {
                if (front() && host != _host) setState(() => _host = host);
              },
              onLoading: (loading) {
                if (!front()) return;
                if (loading) {
                  _startTimer();
                } else {
                  _timeout?.cancel();
                }
                setState(() => _loading = loading);
              },
              onPublicPage: (page, title) {
                if (front()) _remember(page, title);
              },
            ),
          ),
        ),
      ),
    );
  }

  void _showWebsite() {
    if (!mounted) return;
    setState(() {
      _official = true;
      _checkingPage = false;
    });
    _monitorSite();
  }

  void _onPage(Uri origin, bool finished) {
    if (!mounted) return;
    if (_current?.path == '/my/subscribed' &&
        origin.path != '/my/subscribed' &&
        origin.host != XmSite.login.host) {
      _account.unconfirmed();
      _awaitingSubscriptions = false;
    }
    final token = ++_visit;
    final changed = _current != origin;
    _current = origin;
    _directCheck?.cancel();
    _wake?.cancel();
    if (changed) {
      _catalog = null;
      _forceSite = false;
      if (origin.host == XmSite.login.host) {
        if (_awaitingSubscriptions) _account.redirected();
        _awaitingSubscriptions = false;
      } else if (origin.path == '/my/subscribed') {
        _awaitingSubscriptions = true;
        _account.checking();
      }
    }
    if (!canReadCatalog(origin)) {
      if (_listening == null) _transport.detach();
      setState(() {
        _catalog = null;
        _checkingPage = false;
      });
      return;
    }
    setState(() => _checkingPage = !_official && _catalog == null);
    if (!finished) return;
    final currentView = _view.currentState;
    if (currentView == null) return;
    if (_listening == null) {
      _transport.attach(currentView.query, showSite: _needsOfficialPlayer);
    }
    _transport.setVisible(widget.window.visible);
    _monitorSite();
    _wake = Timer(
      const Duration(milliseconds: 115),
      () => _read(token, origin, 0),
    );
  }

  Future<void> _read(int token, Uri origin, int attempt) async {
    final result = await _view.currentState?.query(SiteAction.catalog);
    if (!mounted || token != _visit) return;
    if (result?['guarded'] == true || result?['unavailable'] == true) {
      _account.unconfirmed();
      setState(() {
        _forceSite = true;
        _checkingPage = false;
      });
      _monitorSite();
      if (result?['unavailable'] == true) {
        showFlowBanner('官网未返回相关结果，可换个词或切换手机版');
      }
      return;
    }
    final page = SpokenCatalog.decode(result, origin);
    const waits = [190, 350, 650, 980, 1660, 2300];
    final ready =
        page != null &&
        (page.entries.isNotEmpty ||
            (page.kind == CatalogKind.sound && page.title != '单集') ||
            (page.kind == CatalogKind.subscriptions &&
                result?['confirmed'] == true &&
                attempt >= 3) ||
            (page.kind == CatalogKind.album &&
                page.title != '专辑' &&
                attempt >= 4));
    if (!ready) {
      if (attempt < waits.length) {
        _wake = Timer(
          Duration(milliseconds: waits[attempt]),
          () => _read(token, origin, attempt + 1),
        );
      } else {
        if (origin.path == '/my/subscribed') _account.unconfirmed();
        setState(() {
          _checkingPage = false;
          _forceSite = true;
        });
      }
      return;
    }
    if (page.kind == CatalogKind.subscriptions &&
        result?['confirmed'] == true) {
      _awaitingSubscriptions = false;
      _account.verified();
      unawaited(flushSiteSession());
    }
    setState(() {
      _checkingPage = false;
      _catalog = page;
      if (page.page != null) _title = page.title;
    });
    _monitorSite();
    if (page.page case final refId?) {
      unawaited(
        ref.read(spokenShelfProvider.notifier).visit(refId, page.title),
      );
    }
    // Lazy artwork can complete after the catalogue becomes interactive.
    if (attempt < 3 &&
        page.entries.any(
          (e) => e.page.kind == SpokenKind.album && e.cover == null,
        )) {
      _wake = Timer(
        const Duration(milliseconds: 1150),
        () => _read(token, origin, 3),
      );
    }
  }

  void _openItem(SpokenEntry item) {
    _official = false;
    _portal.open(item.page.url);
  }

  Future<void> _play(SpokenEntry? item) async {
    if (!await _takeOver() || !mounted) return;
    final token = _visit;
    final fallback = _catalog?.episodes.where((e) => e.canPlay).firstOrNull;
    final entry = item ?? (_catalog?.canPlay == true ? null : fallback);
    final before = _transport.media;
    final accepted = await _transport.invoke(
      entry == null ? SiteAction.startPage : SiteAction.selectEpisode,
      episode: entry?.page,
    );
    if (!mounted || token != _visit) return;
    if (!accepted) {
      _showWebsite();
      return;
    }
    // The website may ask for login, confirmation, or reserve the item for
    // its official app. Never invent a playing state based on a button tap.
    await Future<void>.delayed(const Duration(milliseconds: 2350));
    if (!mounted || token != _visit) return;
    final now = _transport.media;
    if (now == null || (!now.playing && now.title == before?.title)) {
      _showWebsite();
      showFlowBanner('请在官网查看本集的收听条件');
    }
  }

  Future<void> _flip(bool next) async {
    final origin = _current;
    if (origin == null) return;
    final result = await _view.currentState?.query(
      next ? SiteAction.pageForward : SiteAction.pageBack,
    );
    if (result?['ok'] == true && mounted) {
      _wake?.cancel();
      final token = ++_visit;
      _wake = Timer(
        const Duration(milliseconds: 690),
        () => _read(token, origin, 0),
      );
    }
  }

  Future<bool> _back() async {
    if (await _view.currentState?.goBack() == true) return true;
    return _returnToAudio();
  }

  @override
  void initState() {
    super.initState();
    _transport = ref.read(spokenTransportProvider);
    _account = ref.read(spokenSessionProvider.notifier);
    _awaitingSubscriptions = _request == XmSite.subscriptions;
    _checkingPage = canReadCatalog(_request);
    _host = widget.window.request!.host;
    _portal = ref.read(spokenWindowProvider.notifier)..navigateBack = _back;
    _startTimer();
  }

  @override
  void didUpdateWidget(_BrowserPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.window.visible != widget.window.visible) {
      _transport.setVisible(widget.window.visible);
      _monitorSite();
      if (!widget.window.visible) unawaited(flushSiteSession());
    }
    if (widget.window.revision != oldWidget.window.revision) {
      _keepPlaying(oldWidget.window);
      _restoredRevision = null;
      _visit++;
      _wake?.cancel();
      _catalog = null;
      _official = false;
      _forceSite = false;
      _awaitingSubscriptions = widget.window.request == XmSite.subscriptions;
      _checkingPage = canReadCatalog(widget.window.request!);
      _layoutTarget = null;
      if (_mobile && !XmSite.canChangeLayout(widget.window.request!)) {
        _mobile = false;
        _view = GlobalKey();
      }
      _host = _request.host;
      _page = null;
      _loading = true;
      _failed = false;
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _wake?.cancel();
    _directCheck?.cancel();
    _account.endCheck();
    _transport.detach();
    if (_portal.navigateBack == _back) _portal.navigateBack = null;
    super.dispose();
  }

  void _startTimer() {
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 32), _fail);
  }

  void _fail() {
    if (!mounted) return;
    _directCheck?.cancel();
    _account.unconfirmed();
    if (_listening == null) _transport.detach();
    _timeout?.cancel();
    setState(() {
      _failed = true;
      _visit++;
      _wake?.cancel();
      _checkingPage = false;
      _catalog = null;
      _loading = false;
      _page = null;
    });
  }

  void _switchLayout() {
    setState(() {
      _visit++;
      _wake?.cancel();
      _catalog = null;
      _official = true;
      _layoutTarget = _page?.url ?? _layoutTarget ?? widget.window.request;
      _mobile = !_mobile;
      _host = _request.host;
      _loading = true;
      _failed = false;
      _page = null;
      _view = GlobalKey();
    });
    _startTimer();
  }

  void _syncCurrent() {
    _transport.start();
    final origin = _current;
    if (origin == null || !canReadCatalog(origin)) return;
    _wake?.cancel();
    unawaited(_read(++_visit, origin, 0));
  }

  void _retry() {
    if (_native && _transport.media?.playing == true) {
      _syncCurrent();
      return;
    }
    if (_failed || _view.currentState == null) {
      setState(() {
        _failed = false;
        _loading = true;
        _view = GlobalKey();
      });
      _startTimer();
    } else {
      unawaited(_view.currentState!.refresh());
    }
  }

  void _remember(SpokenRef? page, String title) {
    if (!mounted) return;
    setState(() {
      _page = page;
      _title = title;
    });
    if (page != null) {
      unawaited(ref.read(spokenShelfProvider.notifier).visit(page, title));
    }
  }

  Future<void> _toggle() async {
    final page = _page;
    if (page == null) return;
    final ok = await ref
        .read(spokenShelfProvider.notifier)
        .visit(page, _title, toggle: true);
    if (!mounted) return;
    final saved = ref
        .read(spokenShelfProvider)
        .any((e) => e.page == page && e.saved);
    showFlowBanner(ok ? (saved ? '已加入我的收藏' : '已取消收藏') : '未能保存收藏');
  }

  Future<void> _browser() async {
    final uri = widget.window.request!;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    showFlowBanner(
      '无法启动浏览器，点此复制官网链接',
      onTap: () => copyToClipboard(uri.toString()),
    );
  }

  void _search() {
    if (_query.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    _portal.open(XmSite.search(_query));
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.colorScheme;
    final refresh = IconButtonData(
      glyph: AppGlyphs.refresh,
      tooltip: '刷新',
      onPressed: _retry,
    );
    final saved =
        _page != null &&
        ref.watch(
          spokenShelfProvider.select(
            (items) => items.any((e) => e.saved && e.page == _page),
          ),
        );
    return ColoredBox(
      color: SurfaceLevel.page.colorOf(theme),
      child: Scaffold(
        key: _scaffold,
        title: '喜马拉雅',
        backAction: _portal.back,
        isLoading: _loading || _checkingPage,
        searchInBar: true,
        searchState: AppBarSearchState(
          onSearch: (query) => _query = query,
          onSubmit: ({required back}) {
            _search();
          },
        ),
        iconActions: [refresh],
        searchActions: [refresh],
        body: Builder(
          builder: (inner) => Padding(
            padding: EdgeInsets.only(top: inner.contentTopPadding),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 10, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _native
                                ? switch (_catalog!.kind) {
                                    CatalogKind.subscriptions => '我的订阅 · 已登录',
                                    CatalogKind.album => '专辑详情',
                                    CatalogKind.sound => '单集详情',
                                    CatalogKind.search => '搜索结果',
                                    CatalogKind.home => '推荐',
                                  }
                                : _host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote
                                .of(inner)
                                .copyWith(color: theme.onSurfaceVariant),
                          ),
                        ),
                        if (_catalog != null && !_forceSite)
                          TonalButton(
                            key: const ValueKey('xm-mode'),
                            size: TonalButtonSize.compact,
                            label: _native ? '官网' : '流光',
                            onPressed: () {
                              setState(() => _official = !_official);
                              _monitorSite();
                            },
                          ),
                        if (!_native &&
                            (Platform.isAndroid || Platform.isIOS) &&
                            _host != XmSite.login.host &&
                            XmSite.canChangeLayout(_page?.url ?? _request))
                          TonalButton(
                            key: const ValueKey('xm-layout'),
                            size: TonalButtonSize.compact,
                            label: _mobile ? '电脑版' : '手机版',
                            onPressed: _switchLayout,
                          ),
                        if (_page != null)
                          IconButton(
                            key: const ValueKey('xm-pin'),
                            tooltip: saved ? '取消收藏' : '收藏到本机',
                            icon: GlyphIcon(
                              saved
                                  ? MusicGlyphs.heartSolid
                                  : MusicGlyphs.heart,
                              size: 20,
                            ),
                            onPressed: _toggle,
                          ),
                        IconButton(
                          key: const ValueKey('xm-minimise'),
                          tooltip: '收起并保留网页',
                          icon: const GlyphIcon(AppGlyphs.chevronDown),
                          onPressed: _portal.hide,
                        ),
                        IconButton(
                          key: const ValueKey('xm-close'),
                          tooltip: '关闭网页并停止收听',
                          icon: const GlyphIcon(AppGlyphs.close),
                          onPressed: _portal.close,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_listening case final slot?)
                          _slot(slot, background: true),
                        if (_failed)
                          _error(inner)
                        else
                          _slot(_front, background: false),
                        if (_checkingPage && !_native)
                          ColoredBox(
                            color: SurfaceLevel.page.colorOf(theme),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 14,
                                children: [
                                  const ActivityIndicator(),
                                  Text(
                                    '正在读取喜马拉雅',
                                    style: AppTextStyle.footnote.of(inner),
                                  ),
                                  TonalButton(
                                    size: TonalButtonSize.compact,
                                    label: '直接查看官网',
                                    onPressed: _showWebsite,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_native)
                          ColoredBox(
                            color: SurfaceLevel.page.colorOf(theme),
                            child: Column(
                              children: [
                                Expanded(
                                  child: CatalogPanel(
                                    catalog: _catalog!,
                                    onOpen: _openItem,
                                    onPlay: _play,
                                    onPage: _flip,
                                    onWeb: _showWebsite,
                                  ),
                                ),
                                if (widget.window.visible)
                                  SpokenTransportBar(
                                    onSearch: () =>
                                        _scaffold.currentState?.openSearch(),
                                    onRefresh: _syncCurrent,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _error(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          Text('未能打开喜马拉雅', style: AppTextStyle.headline.of(context)),
          Text(
            Platform.isWindows
                ? '请检查网络和 WebView2 运行时。外部浏览器使用独立的登录状态。'
                : '请检查网络或更新系统 WebView。外部浏览器使用独立的登录状态。',
            textAlign: TextAlign.center,
            style: AppTextStyle.footnote.of(context),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton(onPressed: _retry, child: const Text('重新加载')),
              TonalButton(label: '在浏览器打开', onPressed: _browser),
            ],
          ),
        ],
      ),
    ),
  );
}
