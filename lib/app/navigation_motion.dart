import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// Drive the entire footer with the first detail route. Menus, sheets, and
/// pages above that route have no influence on the base page's navigation.
/// An interactive drag automatically drives the dock in both directions.
class NavigationMotion extends NavigatorObserver {
  final depth = ValueNotifier<double>(0);
  TransitionRoute<dynamic>? _detail;
  bool _disposed = false;

  void _sample() {
    final route = _detail;
    if (_disposed || route == null) return;
    final amount = route.animation?.value ?? (route.isActive ? 1.0 : 0.0);
    depth.value = amount.clamp(0.0, 1.0);
  }

  void _release() {
    _detail?.animation?.removeListener(_sample);
    _detail = null;
  }

  void _bind(TransitionRoute<dynamic> route) {
    _release();
    _detail = route;
    route.animation?.addListener(_sample);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_detail == route) _sample();
    });
    route.completed.whenComplete(() {
      if (_disposed || route != _detail) return;
      _release();
      depth.value = 0;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute?.settings is RootPage &&
        route is TransitionRoute &&
        route is! PopupRoute) {
      _bind(route);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (_detail != null && _detail == oldRoute && newRoute is TransitionRoute) {
      _bind(newRoute);
    }
  }

  void dispose() {
    _disposed = true;
    _release();
    depth.dispose();
  }
}
