import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/spoken/catalog.dart';
import '../../core/spoken/session.dart';
import '../../core/spoken/site_reader.dart';
import '../../core/spoken/ximalaya_site.dart';

/// Session storage is owned by the system web runtime, never copied to Flutter,
/// logs, shared preferences or a remote service. There is no script bridge.
class OfficialView extends StatefulWidget {
  const OfficialView({
    super.key,
    required this.request,
    required this.mobile,
    required this.revision,
    required this.onLocation,
    required this.onPage,
    required this.onFailure,
    required this.onBlocked,
    required this.onLoading,
    required this.onPublicPage,
  });

  final Uri request;
  final bool mobile;
  final int revision;
  final ValueChanged<String> onLocation;
  final void Function(Uri, bool) onPage;
  final VoidCallback onFailure, onBlocked;
  final ValueChanged<bool> onLoading;
  final void Function(SpokenRef? page, String title) onPublicPage;

  @override
  State<OfficialView> createState() => OfficialViewState();
}

class OfficialViewState extends State<OfficialView> {
  static Future<WebViewEnvironment>? _windows;
  InAppWebViewController? _controller;
  bool _ready = false;
  WebViewEnvironment? _environment;
  int _revision = 0;
  int _navigation = 0;
  Uri? _origin;
  bool _mediaStarted = false;

  // Android does not carry a Flutter tap into an HTML media element. Allow
  // that tap to start playback only for the selected catalogue document.
  Future<void> _mediaGesture(InAppWebViewController view, bool enable) async {
    if (!Platform.isAndroid || enable == _mediaStarted) return;
    try {
      final settings = await view.getSettings();
      if (settings == null || !mounted) return;
      settings.mediaPlaybackRequiresUserGesture = !enable;
      settings.javaScriptBridgeEnabled = false;
      await view.setSettings(settings: settings);
      _mediaStarted = enable;
    } on Exception {
      // An older runtime may require a direct tap on the official player.
    }
  }

  /// No app-callable JavaScript handler is exposed. Check the location
  /// here and again inside the page because navigation is asynchronous.
  Future<Map?> query(
    SiteAction action, {
    SpokenRef? episode,
    int? seconds,
  }) async {
    final origin = _origin;
    final view = _controller;
    if (view == null || origin == null || !canReadCatalog(origin)) return null;
    final script = siteRequest(
      origin,
      action,
      episode: episode,
      seconds: seconds,
    );
    if (script == null) return null;
    final token = _navigation;
    try {
      if (action == SiteAction.play ||
          action == SiteAction.selectEpisode ||
          action == SiteAction.startPage) {
        await _mediaGesture(view, true);
        if (!mounted || token != _navigation || _origin != origin) return null;
      }
      final raw = await view
          .evaluateJavascript(source: script)
          .timeout(const Duration(seconds: 3));
      if (!mounted || token != _navigation || _origin != origin) return null;
      return spokenMap(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _navigation++;
    if (_controller != null) unawaited(flushSiteSession());
    _controller = null;
    super.dispose();
  }

  static Future<WebViewEnvironment> _createEnvironment() async {
    final version = await WebViewEnvironment.getAvailableVersion();
    if (version == null || version.isEmpty) {
      throw StateError('WebView2 unavailable');
    }
    final storage = await getApplicationSupportDirectory();
    final profile = await Directory(
      p.join(storage.path, 'Ximalaya', 'WebView2'),
    ).create(recursive: true);
    return WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(userDataFolder: profile.path),
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      if (Platform.isWindows) {
        _environment = await (_windows ??= _createEnvironment());
      } else if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) {
        throw UnsupportedError('No web runtime');
      }
      if (!mounted) return;
      setState(() => _ready = true);
    } catch (_) {
      _windows = null;
      if (mounted) widget.onFailure();
    }
  }

  @override
  void didUpdateWidget(OfficialView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision) unawaited(_navigate());
  }

  Future<void> _navigate() async {
    final view = _controller;
    if (view == null ||
        _revision == widget.revision ||
        !XmSite.allows(widget.request)) {
      return;
    }
    _revision = widget.revision;
    try {
      await view.loadUrl(
        urlRequest: URLRequest(url: WebUri.uri(widget.request)),
      );
    } catch (_) {
      if (mounted) widget.onFailure();
    }
  }

  Future<bool> goBack() async {
    final view = _controller;
    if (view == null) return false;
    try {
      if (!await view.canGoBack() || !mounted) return false;
      await view.goBack();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> refresh() async {
    try {
      await _controller?.reload();
    } catch (_) {
      if (mounted) widget.onFailure();
    }
  }

  void _location(WebUri? url, {bool finished = false}) {
    if (!mounted || url == null || !XmSite.allows(url)) return;
    final id = ++_navigation;
    // Never retain query parameters from the account or payment pages.
    final safe = Uri(
      scheme: 'https',
      host: url.host,
      pathSegments: url.pathSegments,
    );
    _origin = finished && canReadCatalog(safe) ? safe : null;
    widget.onPage(safe, finished);
    if (finished &&
        (safe.path == '/my/subscribed' || safe.host == XmSite.login.host)) {
      unawaited(flushSiteSession());
    }
    widget.onLocation(url.host);
    final page = XmSite.reference(url);
    widget.onPublicPage(null, '');
    if (finished && page != null) unawaited(_reportPublicTitle(id, page));
  }

  Future<void> _reportPublicTitle(int id, SpokenRef page) async {
    final view = _controller;
    if (view == null) return;
    try {
      final title = (await view.getTitle())?.trim() ?? '';
      if (!mounted || id != _navigation) return;
      final location = await view.getUrl();
      if (!mounted ||
          id != _navigation ||
          location == null ||
          XmSite.reference(location) != page) {
        return;
      }
      widget.onPublicPage(page, title);
    } catch (_) {
      // A changing web page is not a stable bookmark yet.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.expand();
    // Android's scale is physical pixels per CSS pixel. Keep the whole
    // desktop transport in the initial viewport. A user can still pinch in.
    final width = MediaQuery.sizeOf(context).width;
    final overview =
        Platform.isAndroid &&
        !widget.mobile &&
        widget.request.host != XmSite.login.host &&
        width < 980;
    return InAppWebView(
      webViewEnvironment: _environment,
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        javaScriptBridgeEnabled: false,
        javaScriptCanOpenWindowsAutomatically: false,
        // Android must keep target=_blank links in the same WebView. Its
        // create-window callback does not reliably include the destination.
        supportMultipleWindows: false,
        useShouldOverrideUrlLoading: true,
        allowsInlineMediaPlayback: true,
        // Android handles the container's native media controls when the
        // document first loads. Authentication pages keep direct input.
        mediaPlaybackRequiresUserGesture: !canReadCatalog(widget.request),
        useWideViewPort: true,
        loadWithOverviewMode: true,
        initialScale: overview
            ? (width * MediaQuery.devicePixelRatioOf(context) / 12.4)
                  .floor()
                  .clamp(25, 300)
            : 0,
        builtInZoomControls: true,
        displayZoomControls: false,
        allowFileAccess: false,
        allowContentAccess: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        geolocationEnabled: false,
        safeBrowsingEnabled: true,
        isInspectable: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
        // The mobile site's /my/subscribed redirects to the home page.
        // Use the site's desktop layout, with pinch zoom on small screens.
        preferredContentMode: widget.mobile
            ? UserPreferredContentMode.MOBILE
            : UserPreferredContentMode.DESKTOP,
      ),
      onWebViewCreated: (view) {
        _controller = view;
        unawaited(_navigate());
      },
      onPermissionRequest: (view, request) async => PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.DENY,
      ),
      shouldOverrideUrlLoading: (view, action) async {
        final url = action.request.url;
        if (url != null &&
            (XmSite.allows(url) ||
                (!action.isForMainFrame && url.scheme == 'https'))) {
          return NavigationActionPolicy.ALLOW;
        }
        if (mounted && action.isForMainFrame && url?.scheme != 'about') {
          widget.onBlocked();
        }
        return NavigationActionPolicy.CANCEL;
      },
      onCreateWindow: (view, action) async {
        final target = action.request.url;
        if (target != null && XmSite.allows(target)) {
          await view.loadUrl(urlRequest: URLRequest(url: target));
        } else if (mounted) {
          widget.onBlocked();
        }
        return false;
      },
      onLoadStart: (view, url) {
        if (!mounted) return;
        if (_mediaStarted) unawaited(_mediaGesture(view, false));
        _location(url);
        widget.onLoading(true);
      },
      onLoadStop: (view, url) {
        if (!mounted) return;
        _location(url, finished: true);
        widget.onLoading(false);
      },
      onUpdateVisitedHistory: (view, url, reload) =>
          _location(url, finished: true),
      onReceivedError: (view, request, error) {
        if (mounted &&
            request.isForMainFrame == true &&
            error.type != WebResourceErrorType.CANCELLED &&
            error.type != WebResourceErrorType.UNSUPPORTED_SCHEME) {
          widget.onFailure();
        }
      },
      onReceivedHttpError: (view, request, response) {
        if (mounted &&
            request.isForMainFrame == true &&
            (response.statusCode ?? 0) >= 400) {
          widget.onFailure();
        }
      },
    );
  }
}
