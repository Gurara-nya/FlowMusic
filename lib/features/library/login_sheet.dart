import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';

import '../../app/messages.dart';
import '../../core/player/listening_progress.dart';
import '../../core/providers/netease_client.dart';
import '../../core/providers/ximalaya_client.dart';
import '../../core/settings/app_settings.dart';
import '../../ui/ui.dart';

/// Opens NetEase Cloud Music Login inside prism_ui's optical `showSheet`
/// (`SnapSheetRoute` with `SheetCover` depth recession on the underlying page!).
class NeteaseLoginSheet extends ConsumerStatefulWidget {
  const NeteaseLoginSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showSheet<void>(
      context: context,
      builder: (_) => const NeteaseLoginSheet(),
    );
  }

  @override
  ConsumerState<NeteaseLoginSheet> createState() => _NeteaseLoginSheetState();
}

class _NeteaseLoginSheetState extends ConsumerState<NeteaseLoginSheet> {
  bool _useCookieTab = false;
  final TextEditingController _cookieController = TextEditingController();
  final FocusNode _cookieFocus = FocusNode();

  QrLoginTicket? _ticket;
  String _qrStatusText = '正在生成网易云登录二维码…';
  bool _qrExpired = false;
  bool _verifyingCookie = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _startQrSession();
  }

  Future<void> _startQrSession() async {
    _pollTimer?.cancel();
    setState(() {
      _ticket = null;
      _qrExpired = false;
      _qrStatusText = '正在生成网易云登录二维码…';
    });

    try {
      final ticket = await ref
          .read(neteaseClientProvider)
          .createQrLoginTicket();
      if (!mounted) return;
      setState(() {
        _ticket = ticket;
        _qrStatusText = '请使用网易云音乐 App 扫码授权';
      });
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pollOnce(ticket.unikey),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _qrExpired = true;
        _qrStatusText = '二维码获取失败：$e';
      });
    }
  }

  Future<void> _pollOnce(String unikey) async {
    try {
      final res = await ref
          .read(neteaseClientProvider)
          .pollQrLoginStatus(unikey);
      if (!mounted) return;

      if (res.code == 801) {
        setState(() => _qrStatusText = '等待扫码…');
      } else if (res.code == 802) {
        setState(() => _qrStatusText = '已扫码，请在手机上点击确认登录');
      } else if (res.isExpired) {
        _pollTimer?.cancel();
        setState(() {
          _qrExpired = true;
          _qrStatusText = '二维码已过期，请点击刷新';
        });
      } else if (res.isSuccess) {
        _pollTimer?.cancel();
        setState(() => _qrStatusText = '授权成功，正在同步账号信息…');
        final cookie =
            res.cookieString ?? ref.read(neteaseClientProvider).cookieString;
        final profile = await ref
            .read(appSettingsProvider.notifier)
            .applyCookieAndVerify(cookie);
        if (!mounted) return;
        if (profile != null) {
          Navigator.of(context).maybePop();
          showFlowBanner(
            '欢迎回来，${profile.nickname}',
            level: BannerLevel.success,
          );
        } else {
          setState(() => _qrStatusText = '已授权但未读取到 MUSIC_U，请尝试 Cookie 登录');
        }
      }
    } catch (_) {}
  }

  Future<void> _submitCookie() async {
    final raw = _cookieController.text.trim();
    if (raw.isEmpty) return;
    setState(() => _verifyingCookie = true);
    try {
      final profile = await ref
          .read(appSettingsProvider.notifier)
          .applyCookieAndVerify(raw);
      if (!mounted) return;
      if (profile != null) {
        Navigator.of(context).maybePop();
        showFlowBanner('登录成功：${profile.nickname}', level: BannerLevel.success);
      } else {
        showFlowBanner(
          'Cookie 无效或已过期，请确认包含 MUSIC_U',
          level: BannerLevel.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _verifyingCookie = false);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookieController.dispose();
    _cookieFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      title: '连接网易云音乐',
      body: Builder(
        builder: (innerContext) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            innerContext.contentTopPadding + 16,
            24,
            32,
          ),
          child: Column(
            children: [
              ChoiceBar<bool>(
                segments: const [(false, '扫码登录'), (true, 'Cookie 登录')],
                value: _useCookieTab,
                onChanged: (v) => setState(() => _useCookieTab = v),
              ),
              const SizedBox(height: 28),
              SpringSwap(
                child: !_useCookieTab
                    ? _buildQrPane(innerContext, colorScheme)
                    : _buildCookiePane(innerContext, colorScheme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQrPane(BuildContext context, ColorScheme colorScheme) {
    final ticket = _ticket;
    return Column(
      key: const ValueKey('qr_tab'),
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: const Color(0xFFFFFFFF),
            shape: AppShape.all(FlowRadius.card),
            shadows: const [
              BoxShadow(
                color: Color(0x26000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: SizedBox(
            width: 214,
            height: 214,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ticket == null
                  ? const Center(child: ActivityIndicator())
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomPaint(
                          painter: _RoundedQrPainter(ticket.qrContentUrl),
                        ),
                        if (_qrExpired)
                          ColoredBox(
                            color: const Color(0xE6FFFFFF),
                            child: Center(
                              child: TonalButton(
                                label: '刷新二维码',
                                glyph: AppGlyphs.refresh,
                                onPressed: _startQrSession,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        ChangingText(
          _qrStatusText,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
      ],
    );
  }

  Widget _buildCookiePane(BuildContext context, ColorScheme colorScheme) {
    return Column(
      key: const ValueKey('cookie_tab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: SurfaceLevel.card.colorOf(colorScheme),
            shape: AppShape.all(FlowRadius.row),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _cookieController,
              focusNode: _cookieFocus,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration.collapsed(
                hintText: '粘贴 MUSIC_U=xxx... 或完整网页 Cookie',
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: _verifyingCookie ? null : _submitCookie,
          child: Text(_verifyingCookie ? '正在验证…' : '验证并同步账号'),
        ),
      ],
    );
  }
}

/// Native Ximalaya Login Sheet (QR Code + Cookie tabs) matching NetEase's
/// exact `prism_ui` optical sheet presentation with zero WebView dependency.
class XimalayaLoginSheet extends ConsumerStatefulWidget {
  const XimalayaLoginSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showSheet<void>(
      context: context,
      builder: (_) => const XimalayaLoginSheet(),
    );
  }

  @override
  ConsumerState<XimalayaLoginSheet> createState() => _XimalayaLoginSheetState();
}

class _XimalayaLoginSheetState extends ConsumerState<XimalayaLoginSheet> {
  bool _useCookieTab = false;
  final TextEditingController _cookieController = TextEditingController();
  final FocusNode _cookieFocus = FocusNode();

  XimalayaQrTicket? _ticket;
  String _qrStatusText = '正在生成喜马拉雅登录二维码…';
  bool _qrExpired = false;
  bool _verifyingCookie = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _startQrSession();
  }

  Future<void> _startQrSession() async {
    _pollTimer?.cancel();
    setState(() {
      _ticket = null;
      _qrExpired = false;
      _qrStatusText = '正在生成喜马拉雅登录二维码…';
    });

    try {
      final ticket = await ref
          .read(ximalayaClientProvider)
          .createQrLoginTicket();
      if (!mounted) return;
      setState(() {
        _ticket = ticket;
        _qrStatusText = '请使用喜马拉雅 App 扫码授权';
      });
      _pollTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pollOnce(ticket.qrId),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _qrExpired = true;
        _qrStatusText = '二维码获取失败：$e';
      });
    }
  }

  Future<void> _pollOnce(String qrId) async {
    try {
      final res = await ref
          .read(ximalayaClientProvider)
          .pollQrLoginStatus(qrId);
      if (!mounted) return;

      if (res.isWaiting) {
        setState(() => _qrStatusText = '等待喜马拉雅 App 扫码…');
      } else if (res.isScanned) {
        setState(() => _qrStatusText = '已扫码，请在手机上点击确认登录');
      } else if (res.isExpired) {
        _pollTimer?.cancel();
        setState(() {
          _qrExpired = true;
          _qrStatusText = '二维码已过期，请点击刷新';
        });
      } else if (res.isSuccess) {
        _pollTimer?.cancel();
        setState(() => _qrStatusText = '授权成功，正在同步订阅与收听进度…');
        final cookie =
            res.cookieString ?? ref.read(ximalayaClientProvider).cookieString;
        final profile = await ref
            .read(appSettingsProvider.notifier)
            .applyXimalayaCookieAndVerify(cookie);
        if (!mounted) return;
        if (profile != null) {
          unawaited(ref.read(listeningProgressProvider.notifier).syncFromCloud());
          Navigator.of(context).maybePop();
          showFlowBanner(
            '欢迎回来，${profile.nickname}',
            level: BannerLevel.success,
          );
        } else {
          setState(() => _qrStatusText = '未读取到有效登录凭证，请尝试 Cookie 登录');
        }
      }
    } catch (_) {}
  }

  Future<void> _submitCookie() async {
    final raw = _cookieController.text.trim();
    if (raw.isEmpty) return;
    setState(() => _verifyingCookie = true);
    try {
      final profile = await ref
          .read(appSettingsProvider.notifier)
          .applyXimalayaCookieAndVerify(raw);
      if (!mounted) return;
      if (profile != null) {
        unawaited(ref.read(listeningProgressProvider.notifier).syncFromCloud());
        Navigator.of(context).maybePop();
        showFlowBanner('登录成功：${profile.nickname}', level: BannerLevel.success);
      } else {
        showFlowBanner(
          'Cookie 无效或已过期，请确认包含 1&_token',
          level: BannerLevel.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _verifyingCookie = false);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cookieController.dispose();
    _cookieFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;

    return Scaffold(
      title: '连接喜马拉雅',
      body: Builder(
        builder: (innerContext) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            innerContext.contentTopPadding + 16,
            24,
            32,
          ),
          child: Column(
            children: [
              ChoiceBar<bool>(
                segments: const [(false, '扫码登录'), (true, 'Cookie 登录')],
                value: _useCookieTab,
                onChanged: (v) => setState(() => _useCookieTab = v),
              ),
              const SizedBox(height: 28),
              SpringSwap(
                child: !_useCookieTab
                    ? _buildQrPane(innerContext)
                    : _buildCookiePane(innerContext, colorScheme),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQrPane(BuildContext context) {
    final ticket = _ticket;
    return Column(
      key: const ValueKey('xm_qr_tab'),
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: const Color(0xFFFFFFFF),
            shape: AppShape.all(FlowRadius.card),
            shadows: const [
              BoxShadow(
                color: Color(0x26000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: SizedBox(
            width: 214,
            height: 214,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ticket == null
                  ? const Center(child: ActivityIndicator())
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRSuperellipse(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.memory(
                            ticket.pngBytes,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                        if (_qrExpired)
                          ColoredBox(
                            color: const Color(0xE6FFFFFF),
                            child: Center(
                              child: TonalButton(
                                label: '刷新二维码',
                                glyph: AppGlyphs.refresh,
                                onPressed: _startQrSession,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        ChangingText(
          _qrStatusText,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: AppTextStyle.subheadline.of(context, emphasized: true),
        ),
      ],
    );
  }

  Widget _buildCookiePane(BuildContext context, ColorScheme colorScheme) {
    return Column(
      key: const ValueKey('xm_cookie_tab'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: SurfaceLevel.card.colorOf(colorScheme),
            shape: AppShape.all(FlowRadius.row),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _cookieController,
              focusNode: _cookieFocus,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration.collapsed(
                hintText: '粘贴 1&_token=xxx... 或喜马拉雅网页完整 Cookie',
              ),
            ),
          ),
        ),
        FilledButton(
          onPressed: _verifyingCookie ? null : _submitCookie,
          child: Text(_verifyingCookie ? '正在验证…' : '验证并同步订阅与历史'),
        ),
      ],
    );
  }
}

class _RoundedQrPainter extends CustomPainter {
  _RoundedQrPainter(String data)
    : _qrImage = QrImage(
        QrCode(
          payload: QrPayload.fromString(data),
          errorCorrectLevel: QrErrorCorrectLevel.medium,
        ),
      );

  final QrImage _qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final count = _qrImage.moduleCount;
    if (count <= 0) return;
    final cell = size.width / count;
    final paint = Paint()
      ..color = const Color(0xFF141418)
      ..style = PaintingStyle.fill;

    for (int y = 0; y < count; y++) {
      for (int x = 0; x < count; x++) {
        if (_qrImage.isDark(y, x)) {
          final rect = Rect.fromLTWH(
            x * cell,
            y * cell,
            cell * 0.94,
            cell * 0.94,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.28)),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RoundedQrPainter oldDelegate) => false;
}
