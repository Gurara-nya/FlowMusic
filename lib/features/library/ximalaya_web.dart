import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/messages.dart';
import '../../core/spoken/session.dart';
import '../../core/spoken/source.dart';
import '../../core/spoken/ximalaya_site.dart';
import '../../ui/ui.dart';

abstract final class XimalayaWeb {
  static final subscriptions = XmSite.subscriptions;
  static final login = XmSite.login;
  static final home = XmSite.home;

  static Uri search(String keywords) => XmSite.search(keywords);

  static Future<void> show(BuildContext context) =>
      showSheet<void>(context: context, builder: (_) => const _WebPortal());
}

class _WebPortal extends ConsumerStatefulWidget {
  const _WebPortal();
  @override
  ConsumerState<_WebPortal> createState() => _WebPortalState();
}

class _WebPortalState extends ConsumerState<_WebPortal> {
  void _open(Uri url) {
    final portal = ref.read(spokenWindowProvider.notifier);
    ref.read(flowSourceProvider.notifier).select(FlowSource.spoken);
    Navigator.of(context).maybePop();
    portal.open(url);
  }

  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() {
    final text = _query.text.trim();
    if (text.isEmpty || text == '.' || text == '..') return;
    FocusScope.of(context).unfocus();
    _open(XimalayaWeb.search(text));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final session = ref.watch(spokenSessionProvider);
    final known =
        session == SpokenSession.current || session == SpokenSession.remembered;
    final muted = AppTextStyle.footnote
        .of(context)
        .copyWith(color: cs.onSurfaceVariant);
    return Scaffold(
      title: '喜马拉雅',
      body: Builder(
        builder: (context) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            22,
            context.contentTopPadding + 12,
            22,
            36,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: SurfaceLevel.card.colorOf(cs),
                  shape: AppShape.all(FlowRadius.card),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.title,
                        style: AppTextStyle.title3.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        known
                            ? '打开「我的订阅」会在本机验证登录并读取官网当前页的专辑。需要切换账号时，请在官网退出后重新登录。'
                            : '使用喜马拉雅 App 扫码，登录保留在本机。流光读取官网可见的专辑、分集和播放状态，收听范围由官网决定。',
                        style: muted,
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton(
                            key: const ValueKey('xm-login'),
                            onPressed: () => _open(XimalayaWeb.login),
                            child: Text(known ? '重新登录' : '在官网登录'),
                          ),
                          TonalButton(
                            key: const ValueKey('xm-subscribed'),
                            label: '我的订阅',
                            onPressed: () => _open(XimalayaWeb.subscriptions),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'passport.ximalaya.com',
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                '搜索有声内容',
                style: AppTextStyle.headline.of(context, emphasized: true),
              ),
              const SizedBox(height: 10),
              SearchField(
                controller: _query,
                hintText: '有声书、播客或主播',
                onSubmitted: _search,
                trailing: IconButton(
                  tooltip: '在喜马拉雅搜索',
                  icon: const GlyphIcon(Glyphs.search),
                  onPressed: _search,
                ),
              ),
              const SizedBox(height: 10),
              Text('只在提交搜索时把关键词发送到喜马拉雅。订阅和会员权益以官网为准。', style: muted),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  TonalButton(
                    label: '打开首页',
                    onPressed: () => _open(XimalayaWeb.home),
                  ),
                  TonalButton(
                    label: '复制登录链接',
                    onPressed: () =>
                        copyToClipboard(XimalayaWeb.login.toString()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class XimalayaEntry extends ConsumerWidget {
  const XimalayaEntry({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    return PressSurface(
      key: const ValueKey('ximalaya-web'),
      onPressed: () => XimalayaWeb.show(context),
      fill: SurfaceLevel.card.colorOf(cs),
      shape: AppShape.all(FlowRadius.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          spacing: 12,
          children: [
            SizedBox(
              width: 50,
              child: Center(
                child: GlyphIcon(
                  MusicGlyphs.volume,
                  size: 23,
                  color: cs.primary,
                ),
              ),
            ),
            Expanded(
              child: Text(
                '喜马拉雅',
                style: AppTextStyle.subheadline.of(context, emphasized: true),
              ),
            ),
            Text(
              ref.watch(spokenSessionProvider).title,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            GlyphIcon(
              AppGlyphs.chevronForward,
              size: 15,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
