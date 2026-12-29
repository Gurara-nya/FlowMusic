part of 'now_playing_page.dart';

final RegExp _leadingTimestampPattern = RegExp(
  r'^\s*[\[【(（]?(\d{1,2}:\d{2}(?::\d{2})?)[\]】)）]?\s*[-—–:：·]?\s*(.+)$',
);

int? _parseTimestampMs(String clock) {
  final parts = clock.split(':');
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]);
    final s = int.tryParse(parts[1]);
    if (m == null || s == null || s >= 60) return null;
    return (m * 60 + s) * 1000;
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final s = int.tryParse(parts[2]);
    if (h == null || m == null || s == null || m >= 60 || s >= 60) return null;
    return (h * 3600 + m * 60 + s) * 1000;
  }
  return null;
}

class _PlainIntroPane extends ConsumerStatefulWidget {
  const _PlainIntroPane({required this.playback});

  final PlaybackState playback;

  @override
  ConsumerState<_PlainIntroPane> createState() => _PlainIntroPaneState();
}

class _PlainIntroPaneState extends ConsumerState<_PlainIntroPane> {
  bool _showFullDraft = false;
  int? _lastTrackId;

  @override
  Widget build(BuildContext context) {
    final (lyrics, loading) = ref.watch(
      playerControllerProvider.select((s) => (s.lyrics, s.isLoadingLyrics)),
    );
    final track = widget.playback.currentTrack;
    if (track?.id != _lastTrackId) {
      _lastTrackId = track?.id;
      _showFullDraft = false;
    }
    return SpringSwap(
      resizes: false,
      fadeThrough: true,
      child: _body(context, lyrics, loading),
    );
  }

  Widget _body(BuildContext context, ParsedLyrics lyrics, bool loading) {
    if (loading && lyrics.isEmpty) {
      return const Center(
        key: ValueKey('intro-loading'),
        child: ActivityIndicator(size: 24, color: Color(0xCCFFFFFF)),
      );
    }
    final track = widget.playback.currentTrack;
    final controller = ref.read(playerControllerProvider.notifier);
    final paragraphs = [
      for (final line in lyrics.lines)
        if (line.text.trim().isNotEmpty) line.text.trim(),
    ];
    if (paragraphs.isEmpty) {
      return Center(
        key: const ValueKey('intro-empty'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              track?.album.name.isNotEmpty == true
                  ? '${track!.album.name}\n暂无单集文字简介'
                  : '暂无单集文字简介',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xB2FFFFFF),
                fontSize: 15,
                height: 1.6,
              ),
            ),
            if (track != null && track.album.id > 0)
              _IntroActionPill(
                glyph: MusicGlyphs.album,
                label: '查看专辑详情',
                onTap: () => _openAlbumSheet(context, track),
              ),
          ],
        ),
      );
    }

    const foldLimit = 18;
    final canFoldLongText = paragraphs.length > foldLimit;
    final headParagraphs = canFoldLongText
        ? paragraphs.take(foldLimit).toList()
        : paragraphs;
    final extraParagraphs = canFoldLongText
        ? paragraphs.skip(foldLimit).toList()
        : const <String>[];
    final anchorId = track?.artists.firstOrNull?.id ?? 0;
    final headSkipSec =
        track?.headSkipSec ?? widget.playback.streamInfo?.headSkipSec;

    return _PlayerList(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            16,
            FlowGeometry.edge,
            36,
          ),
          sliver: SliverToBoxAdapter(
            child: DecoratedBox(
              decoration: const ShapeDecoration(
                color: Color(0x18FFFFFF),
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(FlowRadius.card),
                  ),
                  side: BorderSide(color: Color(0x1EFFFFFF)),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (track != null) ...[
                      Text(
                        track.name,
                        style: const TextStyle(
                          color: Color(0xFFFFFFFF),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          track.artistNames,
                          if (track.album.name.isNotEmpty) track.album.name,
                          if (track.playCount >= 1000)
                            '${formatCompactCount(track.playCount)}播放',
                          if (track.publishedAt != null &&
                              track.publishedAt!.isNotEmpty)
                            track.publishedAt!,
                        ].join(' · '),
                        style: const TextStyle(
                          color: Color(0x9EFFFFFF),
                          fontSize: 12.5,
                        ),
                      ),
                      if (track.album.id > 0 ||
                          anchorId > 0 ||
                          (headSkipSec != null && headSkipSec > 0)) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (track.album.id > 0)
                              _IntroActionPill(
                                glyph: MusicGlyphs.album,
                                label: '所属专辑',
                                onTap: () => _openAlbumSheet(context, track),
                              ),
                            if (anchorId > 0)
                              _IntroActionPill(
                                glyph: MusicGlyphs.user,
                                label: '主播主页',
                                onTap: () => _openAnchorSheet(
                                  context,
                                  AnchorSummary(
                                    uid: anchorId,
                                    nickname: track.artistNames,
                                  ),
                                ),
                              ),
                            if (headSkipSec != null && headSkipSec > 0)
                              _IntroActionPill(
                                glyph: MusicGlyphs.skipNext,
                                label: '跳过片头 ${headSkipSec}s',
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.seek(
                                    Duration(seconds: headSkipSec),
                                  );
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],
                    for (var i = 0; i < headParagraphs.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _buildIntroParagraph(
                        headParagraphs[i],
                        controller,
                        trackDurationMs: track?.durationMs ?? 0,
                      ),
                    ],
                    if (extraParagraphs.isNotEmpty)
                      SpringReveal(
                        visible: _showFullDraft,
                        axis: Axis.vertical,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < extraParagraphs.length; i++) ...[
                              const SizedBox(height: 10),
                              _buildIntroParagraph(
                                extraParagraphs[i],
                                controller,
                                trackDurationMs: track?.durationMs ?? 0,
                              ),
                            ],
                          ],
                        ),
                      ),
                    if (canFoldLongText) ...[
                      const SizedBox(height: 14),
                      Center(
                        child: _IntroActionPill(
                          glyph: AppGlyphs.chevronDown,
                          rotateGlyph: _showFullDraft,
                          label: _showFullDraft
                              ? '收起长文稿'
                              : '展开完整简介与文稿（共 ${paragraphs.length} 段）',
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _showFullDraft = !_showFullDraft);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIntroParagraph(
    String line,
    PlayerController controller, {
    required int trackDurationMs,
  }) {
    if (line == '── 节目文稿 ──') {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: Text(
          '── 节目文稿 ──',
          style: TextStyle(
            color: Color(0xB8FFFFFF),
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      );
    }

    final m = _leadingTimestampPattern.firstMatch(line);
    if (m != null) {
      final clock = m.group(1)!;
      final rest = m.group(2)!.trim();
      final targetMs = _parseTimestampMs(clock);
      if (targetMs != null &&
          rest.isNotEmpty &&
          (trackDurationMs <= 0 || targetMs <= trackDurationMs + 5000)) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1, right: 8),
              child: ElasticPress(
                child: PressSurface(
                  fill: const Color(0x28FFFFFF),
                  shape: AppShape.full,
                  inkColor: const Color(0x44FFFFFF),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    controller.seek(Duration(milliseconds: targetMs));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Text(
                      clock,
                      style: const TextStyle(
                        color: Color(0xFFFFFFFF),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: [ui.FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                rest,
                style: const TextStyle(
                  color: Color(0xEBFFFFFF),
                  fontSize: 14.5,
                  height: 1.6,
                ),
              ),
            ),
          ],
        );
      }
    }

    return Text(
      line,
      style: const TextStyle(
        color: Color(0xEBFFFFFF),
        fontSize: 14.5,
        height: 1.6,
      ),
    );
  }

  void _openAlbumSheet(BuildContext context, Track track) {
    showSheet<void>(
      context: context,
      builder: (_) => ProviderScope(
        overrides: [
          browsePlatformProvider.overrideWithValue(track.platform),
        ],
        child: CollectionDetailPage(
          initialTitle: track.album.name,
          initialCoverUrl: track.album.coverUrl,
          albumId: track.album.id,
          platform: track.platform,
        ),
      ),
    );
  }

  void _openAnchorSheet(BuildContext context, AnchorSummary anchor) {
    showSheet<void>(
      context: context,
      builder: (_) => ProviderScope(
        overrides: [
          browsePlatformProvider.overrideWithValue(MusicPlatformId.ximalaya),
        ],
        child: AnchorDetailPage(initialAnchor: anchor),
      ),
    );
  }
}

class _IntroActionPill extends StatelessWidget {
  const _IntroActionPill({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.rotateGlyph = false,
  });

  final Glyph glyph;
  final String label;
  final VoidCallback onTap;
  final bool rotateGlyph;

  @override
  Widget build(BuildContext context) {
    return ElasticPress(
      child: PressSurface(
        fill: const Color(0x22FFFFFF),
        shape: AppShape.full,
        inkColor: const Color(0x40FFFFFF),
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SpringBuilder(
                value: rotateGlyph ? 1.0 : 0.0,
                spring: Springs.layout,
                builder: (context, turn, child) => Transform.rotate(
                  angle: turn * math.pi,
                  child: child,
                ),
                child: GlyphIcon(
                  glyph,
                  size: 13.5,
                  color: const Color(0xE8FFFFFF),
                ),
              ),
              const SizedBox(width: 5),
              SpringSize(
                axis: Axis.horizontal,
                alignment: Alignment.centerLeft,
                child: ChangingText(
                  label,
                  style: const TextStyle(
                    color: Color(0xF0FFFFFF),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommentsPane extends StatelessWidget {
  const _CommentsPane({required this.playback});

  final PlaybackState playback;

  @override
  Widget build(BuildContext context) =>
      SpringSwap(resizes: false, fadeThrough: true, child: _body(context));

  Widget _body(BuildContext context) {
    if (playback.isLoadingComments) {
      return const Center(
        key: ValueKey('comments-loading'),
        child: ActivityIndicator(size: 24, color: Color(0xCCFFFFFF)),
      );
    }
    if (playback.comments.isEmpty) {
      return const Center(
        child: Text(
          '暂无热门评论',
          style: TextStyle(color: Color(0xB2FFFFFF), fontSize: 15),
        ),
      );
    }

    return _PlayerList(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            16,
            FlowGeometry.edge,
            36,
          ),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 96.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _CommentCard(comment: playback.comments[index]),
              );
            }, childCount: playback.comments.length),
          ),
        ),
      ],
    );
  }
}

class _CommentCard extends StatefulWidget {
  const _CommentCard({required this.comment});

  final SongComment comment;

  @override
  State<_CommentCard> createState() => _CommentCardState();
}

class _CommentCardState extends State<_CommentCard> {
  bool _repliesExpanded = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.comment;
    final avatar = resizePlatformImage(
      c.avatarUrl,
      256,
      platform:
          c.avatarUrl != null && c.avatarUrl!.contains('xmcdn.com')
          ? MusicPlatformId.ximalaya
          : MusicPlatformId.netease,
    );
    final replies = c.replies;
    final hasExtraReplies = replies.length > 1;

    return DecoratedBox(
      decoration: const ShapeDecoration(
        color: Color(0x1CFFFFFF),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(FlowRadius.row)),
          side: BorderSide(color: Color(0x1EFFFFFF)),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipOval(
                  child: avatar != null
                      ? MusicArtwork.network(avatar, width: 28, height: 28)
                      : Container(
                          width: 28,
                          height: 28,
                          color: const Color(0x33FFFFFF),
                        ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    c.userName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ),
                const GlyphIcon(
                  MusicGlyphs.heart,
                  size: 13,
                  color: Color(0x99FFFFFF),
                ),
                const SizedBox(width: 4),
                Text(
                  '${c.likedCount}',
                  style: const TextStyle(
                    color: Color(0x99FFFFFF),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              c.content,
              style: const TextStyle(
                color: Color(0xEBFFFFFF),
                fontSize: 14,
                height: 1.45,
              ),
            ),
            if (replies.isNotEmpty) ...[
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: const ShapeDecoration(
                  color: Color(0x14FFFFFF),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                    side: BorderSide(color: Color(0x18FFFFFF)),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildReplyLine(replies.first),
                      if (hasExtraReplies)
                        SpringReveal(
                          visible: _repliesExpanded,
                          axis: Axis.vertical,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 1; i < replies.length; i++) ...[
                                const SizedBox(height: 7),
                                _buildReplyLine(replies[i]),
                              ],
                            ],
                          ),
                        ),
                      if (hasExtraReplies) ...[
                        const SizedBox(height: 7),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(
                              () => _repliesExpanded = !_repliesExpanded,
                            );
                          },
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SpringSize(
                                axis: Axis.horizontal,
                                alignment: Alignment.centerLeft,
                                child: ChangingText(
                                  _repliesExpanded
                                      ? '收起回复'
                                      : '展开全部 ${replies.length} 条回复',
                                  style: const TextStyle(
                                    color: Color(0xB8FFFFFF),
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),
                              SpringBuilder(
                                value: _repliesExpanded ? 1.0 : 0.0,
                                spring: Springs.layout,
                                builder: (context, turn, child) =>
                                    Transform.rotate(
                                      angle: turn * math.pi,
                                      child: child,
                                    ),
                                child: const GlyphIcon(
                                  AppGlyphs.chevronDown,
                                  size: 12,
                                  color: Color(0xB8FFFFFF),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (c.timeText.isNotEmpty || (c.replyCount > 0 && replies.isEmpty)) ...[
              const SizedBox(height: 6),
              Text(
                [
                  if (c.timeText.isNotEmpty) c.timeText,
                  if (c.replyCount > 0 && replies.isEmpty)
                    '${c.replyCount} 条回复',
                ].join(' · '),
                style: const TextStyle(color: Color(0x75FFFFFF), fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReplyLine(SongComment reply) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '${reply.userName}：',
          style: const TextStyle(
            color: Color(0xCCFFFFFF),
            fontWeight: FontWeight.w700,
          ),
        ),
        TextSpan(
          text: reply.content,
          style: const TextStyle(color: Color(0xD8FFFFFF)),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 12.5, height: 1.42),
  );
}

class _QueuePane extends StatelessWidget {
  const _QueuePane({required this.playback, required this.controller});

  final PlaybackState playback;
  final PlayerController controller;

  static Glyph _glyphForMode(PlaybackRepeatMode mode) => switch (mode) {
    PlaybackRepeatMode.repeatOne => MusicGlyphs.repeatOne,
    PlaybackRepeatMode.shuffle => MusicGlyphs.shuffle,
    PlaybackRepeatMode.sequential => MusicGlyphs.sequential,
    PlaybackRepeatMode.loopAll => MusicGlyphs.repeat,
  };

  @override
  Widget build(BuildContext context) {
    final queue = playback.queue;
    final unit = playback.isSpokenTrack ? '集' : '首';
    final singleAlbumName =
        playback.isSpokenTrack &&
            queue.length > 1 &&
            queue.first.album.id > 0 &&
            queue.every((t) => t.album.id == queue.first.album.id)
        ? queue.first.album.name
        : null;

    return _PlayerList(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            10,
            FlowGeometry.edge,
            8,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                ElasticPress(
                  child: PressSurface(
                    key: const ValueKey('queue-repeat-mode'),
                    fill: const Color(0x20FFFFFF),
                    shape: AppShape.full,
                    inkColor: const Color(0x40FFFFFF),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      controller.cycleRepeatMode();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ChangingGlyph(
                            _glyphForMode(playback.repeatMode),
                            size: 15,
                            color: const Color(0xF0FFFFFF),
                          ),
                          const SizedBox(width: 6),
                          SpringSize(
                            axis: Axis.horizontal,
                            alignment: Alignment.centerLeft,
                            child: ChangingText(
                              playback.repeatMode.label,
                              style: const TextStyle(
                                color: Color(0xF0FFFFFF),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    singleAlbumName != null && singleAlbumName.isNotEmpty
                        ? '$singleAlbumName · ${queue.length} $unit'
                        : '当前队列 · ${queue.length} $unit',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: Color(0x9EFFFFFF),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            FlowGeometry.edge,
            4,
            FlowGeometry.edge,
            36,
          ),
          sliver: SuperSliverList(
            extentEstimation: (index, _) => 62.0,
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = playback.queue[index];
              final isCurrent = index == playback.currentIndex;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: TrackMenu(
                  track: item,
                  queueIndex: index,
                  child: PressSurface(
                    fill: isCurrent
                        ? const Color(0x28FFFFFF)
                        : const Color(0x00000000),
                    shape: AppShape.all(FlowRadius.row),
                    inkColor: const Color(0x40FFFFFF),
                    onPressed: isCurrent
                        ? controller.togglePlayPause
                        : () => controller.jumpToIndex(index),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: FlowGeometry.rowInset,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          TrackArtwork(
                            track: item,
                            current: isCurrent,
                            radius: FlowRadius.thumbnail,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isCurrent
                                        ? Color.lerp(
                                            context.colorScheme.primary,
                                            const Color(0xffffffff),
                                            .48,
                                          )!
                                        : const Color(0xFFFFFFFF),
                                    fontWeight: isCurrent
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0x9EFFFFFF),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.formattedDuration,
                            style: const TextStyle(
                              color: Color(0x85FFFFFF),
                              fontSize: 12,
                              fontFeatures: [ui.FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }, childCount: playback.queue.length),
          ),
        ),
      ],
    );
  }
}

/// A native scroll gesture owns the list until it reaches the top. Reuse
/// its velocity for dismissal without breaking a queue fling or a row tap.
class _PlayerList extends StatefulWidget {
  const _PlayerList({required this.slivers});
  final List<Widget> slivers;
  @override
  State<_PlayerList> createState() => _PlayerListState();
}

class _PlayerListState extends State<_PlayerList> {
  final _scroll = PullDownController(onPull: ExpandingSurface.pullDown);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: _scroll,
    physics: const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    ),
    slivers: widget.slivers,
  );
}
