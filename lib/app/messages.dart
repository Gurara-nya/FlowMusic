import 'package:flutter/services.dart';
import 'package:prism_ui/prism_ui.dart';

export 'package:prism_ui/prism_ui.dart' show BannerLevel;

/// Displays an optical liquid-glass banner message at the top of the screen.
void showFlowBanner(
  String text, {
  BannerLevel level = BannerLevel.info,
  VoidCallback? onTap,
}) {
  final context = rootNavigatorKey.currentContext;
  if (context != null) {
    BannerHost.maybeOf(context)?.show(text, level: level, onTap: onTap);
  }
}

Future<void> copyToClipboard(String text, {String toast = '已复制'}) async {
  await Clipboard.setData(ClipboardData(text: text));
  showFlowBanner(toast, level: BannerLevel.success);
}
