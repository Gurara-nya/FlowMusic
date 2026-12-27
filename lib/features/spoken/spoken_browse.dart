import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/messages.dart';
import '../../app/shell.dart';
import '../../core/spoken/session.dart';
import '../../core/spoken/spoken_shelf.dart';
import '../../core/spoken/ximalaya_site.dart';
import '../../ui/ui.dart';
import 'source_title.dart';

/// A native shelf around the official web player. Search leaves this device
/// only when submitted. Public page visits and actual listening are distinct.
class SpokenBrowse extends ConsumerStatefulWidget {
  const SpokenBrowse({super.key, required this.tab});
  final FlowTab tab;
  @override
  ConsumerState<SpokenBrowse> createState() => _SpokenBrowseState();
}

class _SpokenBrowseState extends ConsumerState<SpokenBrowse> {
  String _query = '';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  SpokenWindow get portal => ref.read(spokenWindowProvider.notifier);
  void _go(Uri url) {
    FocusScope.of(context).unfocus();
    portal.open(url);
  }

  void _submit() {
    if (_query.trim().isNotEmpty) _go(XmSite.search(_query));
  }

  Future<void> _refresh() async {
    if (_query.isNotEmpty) {
      _submit();
      return;
    }
    if (widget.tab == FlowTab.library) {
      try {
        await ref.read(spokenShelfProvider.notifier).reload();
      } catch (_) {
        if (mounted) showFlowBanner('无法刷新本机收藏，请稍后再试');
        return;
      }
      if (!mounted) return;
      showFlowBanner('已刷新本机收藏与浏览记录');
      return;
    }
    _go(XmSite.home);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(spokenSessionProvider);
    final tab = widget.tab;
    final library = tab == FlowTab.library;
    final muted = context.colorScheme.onSurfaceVariant;
    final opened = ref.watch(spokenWindowProvider.select((s) => s.created));
    final rows = ref.watch(spokenShelfProvider);
    final q = _query.toLowerCase();
    final saved = rows
        .where((e) => e.saved && e.title.toLowerCase().contains(q))
        .toList();
    final visits = rows
        .where((e) => !e.saved && e.title.toLowerCase().contains(q))
        .toList();
    final pad = context.listInsets.margin;
    final refresh = IconButtonData(
      glyph: AppGlyphs.refresh,
      tooltip: '刷新',
      onPressed: _refresh,
    );
    return Scaffold(
      title: tab.label,
      titleWidget: SourceTitle(tab.label),
      searchInBar: true,
      searchState: AppBarSearchState(
        onSearch: (text) => setState(() => _query = text.trim()),
        onSubmit: ({required back}) => _submit(),
      ),
      iconActions: [refresh],
      searchActions: [refresh],
      body: Builder(
        builder: (inner) {
          final bottom = BottomInsetScope.of(inner) + 28;
          final home = tab == FlowTab.home;
          return CustomScrollView(
            key: ValueKey('spoken-${tab.name}'),
            controller: _scroll,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  inner.contentTopPadding + 10,
                  pad,
                  12,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (q.isNotEmpty)
                        _Entry(
                          glyph: Glyphs.search,
                          title: '在喜马拉雅搜索「$_query」',
                          subtitle: '搜索有声书、播客、专辑或主播',
                          onTap: _submit,
                        )
                      else ...[
                        if (home) ...[
                          _Feature(opened: opened, onTap: () => portal.show()),
                          const SizedBox(height: 14),
                        ],
                        if (home || library)
                          _Pair(
                            first: _Entry(
                              glyph: MusicGlyphs.library,
                              title: '我的订阅',
                              subtitle: '喜马拉雅账号',
                              onTap: () => _go(XmSite.subscriptions),
                            ),
                            second: _Entry(
                              glyph: session == SpokenSession.current
                                  ? MusicGlyphs.user
                                  : MusicGlyphs.qrCode,
                              title: session.title,
                              subtitle: session.subtitle,
                              onTap: () => _go(
                                ref
                                    .read(spokenSessionProvider.notifier)
                                    .destination,
                              ),
                            ),
                          ),
                        if (!library) ...[
                          if (home) const SizedBox(height: 24),
                          Text(
                            home ? '听点什么' : '分类探索',
                            style: AppTextStyle.title3.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _Genres(
                            compact: home,
                            onSelect: (word) => _go(XmSite.search(word)),
                          ),
                        ],
                        if (tab == FlowTab.explore) ...[
                          const SizedBox(height: 18),
                          _Entry(
                            glyph: MusicGlyphs.explore,
                            title: '浏览喜马拉雅',
                            subtitle: '进入官网发现更多节目',
                            onTap: () => _go(XmSite.home),
                          ),
                        ],
                      ],
                      if (q.isEmpty && library || saved.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _Heading(title: '我的收藏', count: saved.length),
                        if (saved.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 8),
                            child: Text(
                              '打开专辑或单集后，点网页上方的爱心收藏到这台设备。',
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(color: muted),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              if (saved.isNotEmpty)
                _shelf(saved, home && q.isEmpty ? 4 : saved.length, pad),
              if (visits.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(pad, 16, pad, 10),
                  sliver: SliverToBoxAdapter(
                    child: _Heading(
                      title: '最近浏览',
                      count: visits.length,
                      action: library && q.isEmpty
                          ? TonalButton(
                              size: TonalButtonSize.compact,
                              label: '清空记录',
                              onPressed: () async {
                                await ref
                                    .read(spokenShelfProvider.notifier)
                                    .clearVisits();
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                _shelf(visits, library ? visits.length : 4, pad),
              ],
              SliverToBoxAdapter(child: SizedBox(height: bottom)),
            ],
          );
        },
      ),
    );
  }

  Widget _shelf(List<ShelfItem> items, int max, double pad) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: pad),
    sliver: SliverList.builder(
      itemCount: math.min(items.length, max),
      itemBuilder: (context, index) {
        final item = items[index];
        return Padding(
          key: ValueKey(item.page.key),
          padding: const EdgeInsets.only(bottom: 8),
          child: _Entry(
            glyph: item.page.kind == SpokenKind.album
                ? MusicGlyphs.album
                : MusicGlyphs.volume,
            title: item.title,
            subtitle: item.page.kind.label,
            onTap: () => _go(item.page.url),
            trailing: IconButton(
              tooltip: item.saved ? '取消收藏' : '收藏到本机',
              onPressed: () async {
                final ok = await ref
                    .read(spokenShelfProvider.notifier)
                    .visit(item.page, item.title, toggle: true);
                if (!ok) showFlowBanner('未能保存收藏');
              },
              icon: GlyphIcon(
                item.saved ? MusicGlyphs.heartSolid : MusicGlyphs.heart,
                size: 20,
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _Genres extends StatelessWidget {
  const _Genres({required this.compact, required this.onSelect});
  final bool compact;
  final ValueChanged<String> onSelect;
  static const topics = [
    ('有声书', MusicGlyphs.library),
    ('播客', MusicGlyphs.volume),
    ('相声', MusicGlyphs.comments),
    ('人文', AppGlyphs.layers),
    ('历史', AppGlyphs.clock),
    ('悬疑', AppGlyphs.eye),
    ('儿童', AppGlyphs.star),
    ('商业', AppGlyphs.dashboard),
    ('脱口秀', MusicGlyphs.user),
    ('科普', AppGlyphs.sparkle),
    ('评书', MusicGlyphs.lyrics),
    ('外语', AppGlyphs.language),
    ('旅行', AppGlyphs.locate),
    ('故事', MusicGlyphs.album),
    ('情感', MusicGlyphs.heart),
    ('科技', AppGlyphs.bolt),
  ];
  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    const tones = [
      Color(0xff967adb),
      Color(0xff548cd6),
      Color(0xffd38057),
      Color(0xff27a690),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 560 * scale
            ? 4
            : box.maxWidth >= 240 * scale
            ? 2
            : 1;
        final width = (box.maxWidth - 10 * (columns - 1)) / columns;
        final total = compact ? 8 : topics.length;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < total; i++)
              SizedBox(
                width: width,
                child: Builder(
                  builder: (context) {
                    final (word, glyph) = topics[i];
                    final accent = Color.lerp(
                      cs.primary,
                      tones[(i + i ~/ 4) % 4],
                      .55,
                    )!;
                    return PressSurface(
                      shape: AppShape.all(FlowRadius.row),
                      fill: Color.alphaBlend(
                        accent.withValues(alpha: .075),
                        SurfaceLevel.card.colorOf(cs),
                      ),
                      onPressed: () => onSelect(word),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: width > 205 ? 22 : 15,
                          horizontal: width < 137 ? 10 : 15,
                        ),
                        child: Row(
                          spacing: 10,
                          children: [
                            GlyphIcon(glyph, size: 20, color: accent),
                            Expanded(
                              child: Text(
                                word,
                                style: AppTextStyle.subheadline.of(
                                  context,
                                  emphasized: true,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (width > 205)
                              GlyphIcon(
                                AppGlyphs.chevronForward,
                                size: 13,
                                color: accent,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.opened, required this.onTap});
  final bool opened;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final primary = cs.primary;
    return PressSurface(
      onPressed: onTap,
      fill: Color.alphaBlend(
        primary.withValues(alpha: .11),
        SurfaceLevel.card.colorOf(cs),
      ),
      shape: AppShape.all(FlowRadius.card),
      child: LayoutBuilder(
        builder: (context, box) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 23, horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        spacing: 6,
                        children: [
                          GlyphIcon(
                            MusicGlyphs.volume,
                            color: primary,
                            size: 15,
                          ),
                          Flexible(
                            child: Text(
                              '喜马拉雅',
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(color: primary),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        opened ? '返回播放器' : '听书与播客',
                        style: AppTextStyle.title2.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Text(
                        opened ? '继续浏览当前网页' : '打开官方播放器',
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: (box.maxWidth * .33).clamp(70.0, 300.0),
                  height: 86,
                  child: CustomPaint(painter: _SoundMark(primary)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Static decorative mark. No microphone input, fake playback or busy ticker.
class _SoundMark extends CustomPainter {
  const _SoundMark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final n = (size.width / 7).floor();
    final line = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4.2;
    for (var i = 0; i < n; i++) {
      final f = (i + .5) / n;
      final wave = math.sin(f * math.pi);
      final beat = (math.cos(f * 27) + math.sin(f * 12) + 2) / 4;
      final amount = .06 + wave * (.21 + beat * .65);
      final half = size.height * amount * .5;
      final x = f * size.width;
      line.color = color.withValues(alpha: .32 + wave * .6);
      canvas.drawLine(
        Offset(x, size.height * .5 - half),
        Offset(x, size.height * .5 + half),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_SoundMark oldDelegate) => color != oldDelegate.color;
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.count, this.action});
  final String title;
  final int count;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          count == 0 ? title : '$title · $count',
          style: AppTextStyle.title3.of(context, emphasized: true),
        ),
      ),
      ?action,
    ],
  );
}

class _Pair extends StatelessWidget {
  const _Pair({required this.first, required this.second});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < MediaQuery.textScalerOf(context).scale(370)) {
        return Column(spacing: 9, children: [first, second]);
      }
      return Row(
        spacing: 12,
        children: [
          Expanded(child: first),
          Expanded(child: second),
        ],
      );
    },
  );
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.glyph,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });
  final Glyph glyph;
  final String title, subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => PressSurface(
    onPressed: onTap,
    fill: SurfaceLevel.card.colorOf(context.colorScheme),
    shape: AppShape.all(FlowRadius.row),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
      child: Row(
        spacing: 12,
        children: [
          GlyphIcon(glyph, size: 22, color: context.colorScheme.primary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: context.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          trailing ??
              GlyphIcon(
                AppGlyphs.chevronForward,
                size: 14,
                color: context.colorScheme.onSurfaceVariant,
              ),
        ],
      ),
    ),
  );
}
