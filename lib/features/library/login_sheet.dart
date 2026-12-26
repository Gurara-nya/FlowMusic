import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr/qr.dart';

import '../../core/providers/netease_client.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';

/// NetEase Cloud Music Login modal supporting:
/// 1. Official QR Code Scan (`music.163.com/login?codekey=...`) rendered via pure-Dart rounded QR painter
/// 2. Direct `MUSIC_U` / Cookie paste login
class NeteaseLoginSheet extends ConsumerStatefulWidget {
  const NeteaseLoginSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NeteaseLoginSheet(),
    );
  }

  @override
  ConsumerState<NeteaseLoginSheet> createState() => _NeteaseLoginSheetState();
}

class _NeteaseLoginSheetState extends ConsumerState<NeteaseLoginSheet> {
  bool _useCookieTab = false;
  final TextEditingController _cookieController = TextEditingController();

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
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('欢迎回来，${profile.nickname}')),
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
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('登录成功：${profile.nickname}')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cookie 无效或已过期，请确认包含 MUSIC_U')),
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1A1A22) : Colors.white,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.12 : 0.0),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Text(
                      '连接网易云音乐',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.qr_code_rounded, size: 18),
                      label: Text('扫码登录'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.key_rounded, size: 18),
                      label: Text('Cookie 登录'),
                    ),
                  ],
                  selected: {_useCookieTab},
                  onSelectionChanged: (s) {
                    setState(() => _useCookieTab = s.first);
                  },
                ),
                const SizedBox(height: 22),
                if (!_useCookieTab) _buildQrContent() else _buildCookieForm(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQrContent() {
    final ticket = _ticket;
    return Column(
      children: [
        Container(
          width: 210,
          height: 210,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ticket == null
              ? const Center(
                  child: CircularProgressIndicator(color: FlowTheme.accent),
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: _RoundedQrPainter(ticket.qrContentUrl),
                    ),
                    if (_qrExpired)
                      ColoredBox(
                        color: Colors.white.withValues(alpha: 0.88),
                        child: Center(
                          child: FilledButton.icon(
                            onPressed: _startQrSession,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('刷新'),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        Text(
          _qrStatusText,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  Widget _buildCookieForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _cookieController,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: '粘贴 MUSIC_U=xxx... 或完整网页 Cookie',
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: FlowTheme.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _verifyingCookie ? null : _submitCookie,
          child: Text(_verifyingCookie ? '正在验证…' : '验证并登录'),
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
